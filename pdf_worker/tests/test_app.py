import asyncio
import io
import os
import unicodedata
import zipfile
import unittest
import base64
from unittest.mock import patch

import fitz
from fastapi import HTTPException
from fastapi import UploadFile
from PIL import Image

from app import Export, ExportImage, _get_api_key, convert, crop_image, export_html, export_zip, extract_layout_text, is_valid_table


def convert_pdf(document, annotation_mode="both", **options):
    payload = document.tobytes()
    document.close()
    upload = UploadFile(filename="report.pdf", file=io.BytesIO(payload))
    defaults = {
        "extract_images_enabled": True, "image_quality": "high", "strip_headers_footers": True,
        "bind_captions_enabled": True, "extract_annotations_enabled": True,
        "include_yaml_frontmatter": True, "fix_hyphenation_enabled": True, "detect_tables": True,
    }
    return asyncio.run(convert(upload, "", annotation_mode, **(defaults | options)))


class PdfWorkerTest(unittest.TestCase):
    def test_reads_api_key_from_docker_secret_file(self):
        with patch("app.Path.read_text", return_value="x" * 32), patch.dict(os.environ, {"PDF_WORKER_API_KEY_FILE": "/run/secrets/pdf_worker_api_key"}, clear=True):
            self.assertEqual("x" * 32, _get_api_key())

    def test_uses_markitdown_when_pdf_text_is_not_extractable_by_pymupdf(self):
        document = fitz.open()
        document.new_page().insert_text((72, 100), "Report body from MarkItDown")
        with patch("app.extract_layout_text", return_value=""):
            result = convert_pdf(document, include_yaml_frontmatter=False)
        self.assertEqual("markitdown", result["stats"]["parser"])
        self.assertIn("Report body from MarkItDown", result["markdown_content"])

    def test_crop_preserves_selected_pixels_and_format(self):
        for image_format in ("PNG", "WEBP", "JPEG", "GIF"):
            with self.subTest(image_format=image_format):
                source = Image.new("RGB", (200, 300), "white")
                source.paste(Image.new("RGB", (80, 90), "red"), (40, 120))
                data = io.BytesIO()
                source.save(data, format=image_format)
                data.seek(0)
                result = asyncio.run(crop_image(UploadFile(filename="image", file=data), 40, 120, 80, 90))
                with Image.open(io.BytesIO(result.body)) as cropped:
                    self.assertEqual((80, 90), cropped.size)
                    self.assertEqual(image_format, cropped.format)
                    red, green, blue = cropped.convert("RGB").getpixel((40, 45))
                    self.assertGreater(red, 240)
                    self.assertLess(green, 15)
                    self.assertLess(blue, 15)

    def test_crop_rejects_invalid_bounds_and_non_images(self):
        for bounds in [(-1, 0, 20, 20), (0, 0, 0, 20), (90, 0, 20, 20)]:
            data = io.BytesIO()
            Image.new("RGB", (100, 100)).save(data, format="PNG")
            data.seek(0)
            with self.assertRaises(HTTPException) as raised:
                asyncio.run(crop_image(UploadFile(filename="image.png", file=data), *bounds))
            self.assertEqual(422, raised.exception.status_code)
        with self.assertRaises(HTTPException):
            asyncio.run(crop_image(UploadFile(filename="image.png", file=io.BytesIO(b"invalid")), 0, 0, 1, 1))

    def test_removes_repeated_headers_and_footers(self):
        document = fitz.open()
        for page_number in range(1, 4):
            page = document.new_page()
            page.insert_text((72, 20), "Confidential Report")
            page.insert_text((72, 100), f"Revenue for quarter {page_number}")
            page.insert_text((72, 820), f"Page {page_number} of 3")

        result = convert_pdf(document)

        self.assertNotIn("Confidential Report", result["markdown_content"])
        self.assertNotIn("Page 1 of 3", result["markdown_content"])
        self.assertEqual("pymupdf", result["stats"]["parser"])

    def test_extracts_a_grid_table_as_gfm(self):
        document = fitz.open()
        page = document.new_page()
        for x in (72, 172, 272):
            page.draw_line((x, 100), (x, 180))
        for y in (100, 140, 180):
            page.draw_line((72, y), (272, y))
        page.insert_text((82, 125), "Metric")
        page.insert_text((182, 125), "Value")
        page.insert_text((82, 165), "Revenue")
        page.insert_text((182, 165), "120")

        result = convert_pdf(document, "section")

        self.assertIn("|Metric|Value|", result["markdown_content"].replace(" ", ""))
        self.assertEqual(1, result["stats"]["tables_converted"])

    def test_rejects_sparse_equation_layouts_as_tables(self):
        rows = [
            ["", "", "Γ", ""],
            ["", "E", "", ""],
            ["", "", "z⁻⁴", ""],
        ]

        self.assertFalse(is_valid_table(rows))

    def test_honors_disabled_optional_extraction_features(self):
        document = fitz.open()
        page = document.new_page()
        page.insert_text((72, 100), "A wrapped line\ncontinues here.")
        pixmap = fitz.Pixmap(fitz.csRGB, fitz.IRect(0, 0, 120, 100), False)
        pixmap.clear_with(128)
        page.insert_image(fitz.Rect(72, 130, 192, 230), stream=pixmap.tobytes("png"))

        result = convert_pdf(document, extract_images_enabled=False, include_yaml_frontmatter=False, fix_hyphenation_enabled=False)

        self.assertEqual(0, result["stats"]["images_extracted"])
        self.assertNotIn("---", result["markdown_content"])

    def test_unwraps_soft_breaks_and_heals_hyphenation(self):
        document = fitz.open()
        page = document.new_page()
        page.insert_text((72, 100), "A minimal theory of nonradia-\ntive energy transfer from a\ntwo-dimensional moire exciton.\nNext sentence starts here.")
        result = convert_pdf(document, include_yaml_frontmatter=False)
        self.assertIn("A minimal theory of nonradiative energy transfer from a two-dimensional moire exciton. Next sentence starts here.", result["markdown_content"])

    def test_orders_two_column_text_left_before_right(self):
        document = fitz.open()
        page = document.new_page(width=600, height=800)
        page.insert_text((60, 400), "Left column paragraph")
        page.insert_text((330, 350), "Right column paragraph")

        text = extract_layout_text(document)

        self.assertLess(text.index("Left column"), text.index("Right column"))

    def test_inlines_highlight_when_selected(self):
        document = fitz.open()
        page = document.new_page()
        page.insert_text((72, 100), "Revenue improved by 25 percent.")
        annotation = page.add_highlight_annot(page.search_for("improved by 25 percent")[0])
        annotation.update()

        result = convert_pdf(document, "inline")

        self.assertIn("Revenue ==improved by 25 percent.==", result["markdown_content"])
        self.assertNotIn("Extracted Highlights & Notes", result["markdown_content"])

    def test_synthesizes_heading_and_binds_image_caption(self):
        document = fitz.open()
        page = document.new_page()
        pixmap = fitz.Pixmap(fitz.csRGB, fitz.IRect(0, 0, 120, 100), False)
        pixmap.clear_with(128)
        page.insert_text((72, 60), "Financial Overview", fontsize=22, fontname="hebo")
        page.insert_text((72, 100), "Revenue improved during the quarter.", fontsize=11)
        page.insert_image(fitz.Rect(72, 130, 192, 230), stream=pixmap.tobytes("png"))
        page.insert_text((72, 250), "Figure 1: Revenue trend", fontsize=9)

        result = convert_pdf(document)

        self.assertIn("# Financial Overview", result["markdown_content"])
        self.assertIn("![Figure 1: Revenue trend](images/figure_p1_1.png)", result["markdown_content"])
        self.assertEqual(1, result["stats"]["captions_bound"])

    def test_exports_markdown_and_images_as_zip(self):
        response = export_zip(Export(markdown_content="# Report", source_filename="report.pdf", images=[]))

        archive = zipfile.ZipFile(io.BytesIO(response.body))
        self.assertEqual(["report.md"], archive.namelist())
        self.assertEqual(b"# Report", archive.read("report.md"))

    def test_exports_sanitized_html_with_embedded_images(self):
        payload = Export(markdown_content="# Report\n\n![Chart](images/chart.png)\n\n<script>alert(1)</script>", source_filename="report.pdf", images=[ExportImage(filename="chart.png", data_base64=base64.b64encode(b"png-data").decode("ascii"))])

        response = export_html(payload)

        body = response.body.decode()
        self.assertIn("<h1>Report</h1>", body)
        self.assertIn("data:image/png;base64,", body)
        self.assertNotIn("<script>", body)

    def test_extracts_vector_charts_and_diagrams(self):
        document = fitz.open()
        page = document.new_page(width=600, height=800)
        shape = page.new_shape()
        shape.draw_line(fitz.Point(100, 300), fitz.Point(400, 300))
        shape.draw_line(fitz.Point(100, 300), fitz.Point(100, 150))
        shape.draw_rect(fitz.Rect(130, 200, 170, 300))
        shape.draw_rect(fitz.Rect(200, 170, 240, 300))
        shape.draw_rect(fitz.Rect(270, 230, 310, 300))
        shape.finish(color=(0.2, 0.4, 0.8), fill=(0.4, 0.7, 1.0))
        shape.commit()
        page.insert_text(fitz.Point(100, 330), "Grafik 1: Gelir Analizi", fontsize=10)

        result = convert_pdf(document)

        self.assertGreaterEqual(result["stats"]["images_extracted"], 1)
        asset = next(image for image in result["images"] if image["filename"].startswith("figure_p1_"))
        self.assertIn(f"](images/{asset['filename']})", result["markdown_content"])
        self.assertIn("Grafik 1: Gelir Analizi", result["markdown_content"])

    def test_renders_vector_charts_at_the_selected_high_quality_profile(self):
        document = fitz.open()
        page = document.new_page(width=600, height=800)
        page.draw_rect(fitz.Rect(100, 150, 400, 350), color=(0.1, 0.3, 0.8), fill=(0.4, 0.7, 1.0))
        page.draw_line((100, 350), (400, 150), color=(0.0, 0.0, 0.0))
        page.insert_text((100, 380), "Figure 1: Rendered vector chart", fontsize=10)

        result = convert_pdf(document, image_quality="maximum")
        chart = next(image for image in result["images"] if image["filename"].startswith("figure_p1_"))

        self.assertEqual("image/png", chart["content_type"])
        self.assertGreater(chart["width"], 1000)

    def test_renders_mixed_figures_with_their_labels_as_one_asset(self):
        document = fitz.open()
        page = document.new_page(width=600, height=800)
        pixmap = fitz.Pixmap(fitz.csRGB, fitz.IRect(0, 0, 120, 100), False)
        pixmap.clear_with(128)
        page.draw_rect(fitz.Rect(90, 110, 480, 300), color=(0.4, 0.4, 0.4), width=3)
        page.insert_image(fitz.Rect(120, 150, 240, 250), stream=pixmap.tobytes("png"))
        page.insert_image(fitz.Rect(320, 150, 440, 250), stream=pixmap.tobytes("png"))
        page.insert_text((122, 285), "2012 detector", fontsize=11)
        page.insert_text((322, 285), "2014 solar cell", fontsize=11)
        page.insert_text((92, 325), "Fig. 1 Composite figure", fontsize=10)

        result = convert_pdf(document)

        figure = next(image for image in result["images"] if image["filename"].startswith("figure_p1_"))
        self.assertEqual(0, figure["bounds"][0])
        self.assertGreaterEqual(figure["bounds"][3], 335)
        self.assertGreater(figure["width"], 1000)
        self.assertFalse(any(image["filename"].startswith("img_p1_") for image in result["images"]))

    def test_renders_a_captioned_figure_even_when_pdf_object_bounds_are_missing(self):
        document = fitz.open()
        page = document.new_page(width=600, height=800)
        page.insert_text((72, 100), "Figure 1: A fully rendered visual record", fontsize=10)

        result = convert_pdf(document)

        figure = next(image for image in result["images"] if image["filename"].startswith("figure_p1_"))
        self.assertEqual(0, figure["bounds"][0])
        self.assertGreaterEqual(figure["bounds"][3], 108)

    def test_does_not_export_highlight_annotations_as_page_images(self):
        document = fitz.open()
        page = document.new_page()
        page.insert_text((72, 100), "This sentence is highlighted for review.")
        annotation = page.add_highlight_annot(page.search_for("highlighted for review")[0])
        annotation.update()

        result = convert_pdf(document)

        self.assertEqual([], result["images"])

    def test_rejects_pdf_over_the_page_limit(self):
        document = fitz.open()
        for _page_number in range(251):
            document.new_page()

        with self.assertRaises(HTTPException) as raised:
            convert_pdf(document)

        self.assertEqual(422, raised.exception.status_code)

    def test_reports_why_a_pdf_cannot_be_read(self):
        locked = fitz.open()
        locked.new_page().insert_text((72, 100), "Secret")
        locked = locked.tobytes(encryption=fitz.PDF_ENCRYPT_AES_256, user_pw="user", owner_pw="owner")
        scan = fitz.open()
        scan.new_page().draw_rect(fitz.Rect(50, 50, 200, 200), fill=(0, 0, 0))
        cases = {"not_pdf": b"plain text", "unreadable": b"%PDF-1.7 garbage", "encrypted": locked, "no_text": scan.tobytes()}
        for code, payload in cases.items():
            with self.subTest(code=code), self.assertRaises(HTTPException) as raised:
                asyncio.run(convert(UploadFile(filename="a.pdf", file=io.BytesIO(payload)), "", "both", True, "high", True, True, True, True, True, True))
            self.assertEqual((422, code), (raised.exception.status_code, raised.exception.detail))

    def test_replaces_table_text_with_the_table_in_reading_order(self):
        document = fitz.open()
        page = document.new_page()
        page.insert_text((72, 80), "Before the table")
        for row in range(3):
            for column in range(2):
                cell = fitz.Rect(72 + column * 120, 120 + row * 30, 192 + column * 120, 150 + row * 30)
                page.draw_rect(cell)
                page.insert_text((cell.x0 + 8, cell.y0 + 20), f"cell{row}{column}")
        page.insert_text((72, 260), "After the table")

        result = convert_pdf(document, include_yaml_frontmatter=False)
        markdown = result["markdown_content"]

        self.assertEqual(1, markdown.count("cell11"))
        self.assertIn("| cell10 | cell11 |", markdown)
        self.assertLess(markdown.index("Before the table"), markdown.index("cell00"))
        self.assertLess(markdown.index("cell21"), markdown.index("After the table"))
        self.assertEqual(1, result["stats"]["tables_converted"])

    def test_expands_typographic_ligatures(self):
        with patch("app.extract_layout_text", return_value="\ufb01yat ve \ufb02ama"):
            document = fitz.open()
            document.new_page()
            self.assertEqual("fiyat ve flama", convert_pdf(document, include_yaml_frontmatter=False)["markdown_content"])

    def test_keeps_turkish_letters_in_the_exported_filename(self):
        decomposed = unicodedata.normalize("NFD", "Özgür Şirket çalışması.pdf")
        response = export_zip(Export(markdown_content="# A", source_filename=decomposed, images=[]))
        with zipfile.ZipFile(io.BytesIO(response.body)) as archive:
            self.assertEqual(["Özgür-Şirket-çalışması.md"], archive.namelist())
