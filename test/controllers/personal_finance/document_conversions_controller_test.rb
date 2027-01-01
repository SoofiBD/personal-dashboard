require "test_helper"

class PersonalFinance::DocumentConversionsControllerTest < PersonalFinance::IntegrationTest
  setup do
    @user = User.dashboard_owner
    @user.update!(onboarded_at: Time.current)
    @conversion = PersonalFinance::DocumentConversion.create!(user: @user, source_filename: "report.pdf")
    @conversion.source_pdf.attach(io: StringIO.new("%PDF-test"), filename: "report.pdf", content_type: "application/pdf")
    @conversion.complete!(markdown_content: "# Report")
  end

  test "shows the editable workspace for a completed conversion" do
    get finance_document_conversion_path(@conversion)

    assert_response :success
    assert_select "[data-document-workspace]"
    assert_select "[data-md-editor='workspace']"
    assert_select "textarea[data-mde-source]", text: "# Report"
    assert_select "[data-mde-app]"
    assert_select "[data-mde-export]", count: 2
    assert_select "form[action='#{reprocess_finance_document_conversion_path(@conversion)}']"
    assert_select "form[action='#{export_html_finance_document_conversion_path(@conversion)}']"
    assert_select "a[href='#{source_pdf_finance_document_conversion_path(@conversion)}']"
    assert_select ".document-stats"
    assert_select "[data-insert-image]", count: 0
  end

  test "serves the stored source PDF only to its owner" do
    get source_pdf_finance_document_conversion_path(@conversion)

    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_equal "%PDF-test", response.body
    assert_equal "inline", response.headers["Content-Disposition"].split(";").first
  end

  test "offers annotation output modes on the upload form" do
    get finance_document_conversions_path

    assert_response :success
    assert_select "select[name='annotation_mode'] option[selected]", count: 1, text: I18n.t("document_conversions.annotation_both")
    assert_select "select[name='annotation_mode'] option[value='section']"
    assert_select "select[name='annotation_mode'] option[value='inline']"
    assert_select "input[name='conversion_options[extract_images_enabled]'][value='1'][checked]"
    assert_select "select[name='conversion_options[image_quality]']"
  end

  test "opens MarkItDown before finance onboarding is complete" do
    @user.update!(onboarded_at: nil)

    get finance_document_conversions_path

    assert_response :success
    assert_select "h1", text: /PDF.*Markdown|MarkItDown/i
  end

  test "accepts a small PDF and queues conversion" do
    file = Tempfile.new(["small", ".pdf"])
    file.write("%PDF-small")
    file.flush
    upload = Rack::Test::UploadedFile.new(file.path, "application/pdf")

    assert_difference("PersonalFinance::DocumentConversion.count", 1) do
      assert_enqueued_jobs 1, only: PersonalFinance::PdfDocumentConversionJob do
        post finance_document_conversions_path, params: {pdf_file: upload}
      end
    end
    assert_response :redirect
  ensure
    file&.close!
  end

  test "rejects oversized PDF before storing or queuing it" do
    file = Tempfile.new(["oversized", ".pdf"])
    file.truncate(PersonalFinance::DocumentConversion::MAX_SOURCE_PDF_BYTES + 1)
    file.flush
    upload = Rack::Test::UploadedFile.new(file.path, "application/pdf")

    assert_no_difference("PersonalFinance::DocumentConversion.count") do
      assert_no_enqueued_jobs only: PersonalFinance::PdfDocumentConversionJob do
        post finance_document_conversions_path, params: {pdf_file: upload}
      end
    end
    assert_response :unprocessable_entity
  ensure
    file&.close!
  end

  test "rejects a non-PDF upload without storing or queuing it" do
    upload = Rack::Test::UploadedFile.new(StringIO.new("not a pdf"), "application/pdf", original_filename: "fake.pdf")

    assert_no_difference("PersonalFinance::DocumentConversion.count") do
      assert_no_enqueued_jobs only: PersonalFinance::PdfDocumentConversionJob do
        post finance_document_conversions_path, params: {pdf_file: upload}
      end
    end
    assert_response :unprocessable_entity
  end

  test "serves an image asset belonging to the current user" do
    asset = @conversion.assets.build(filename: "img_p1_1.png", content_type: "image/png", byte_size: 3, width: 100, height: 100, page_number: 1)
    asset.file.attach(io: StringIO.new("abc"), filename: asset.filename, content_type: asset.content_type)
    asset.save!

    get finance_document_conversion_asset_path(@conversion, asset)

    assert_response :success
    assert_equal "image/png", response.media_type
    assert_equal "abc", response.body

    get finance_document_conversion_path(@conversion)
    assert_select "button[data-insert-image][data-image-filename='img_p1_1.png']", text: "Markdown’a ekle"
  end

  test "binds gallery image buttons outside the workspace to the editor" do
    source = Rails.root.join("frontend/md-editor/src/mount.tsx").read

    assert_includes source, '"[data-insert-image]"'
  end

  test "persists edited markdown for the current user" do
    patch finance_document_conversion_path(@conversion), params: {document_conversion: {markdown_content: "# Updated report"}}, as: :json

    assert_response :success
    assert_equal "# Updated report", @conversion.reload.markdown_content
  end

  test "destroys the conversion and its extracted assets" do
    asset = @conversion.assets.build(filename: "img_p1_1.png", content_type: "image/png", byte_size: 3, width: 100, height: 100, page_number: 1)
    asset.file.attach(io: StringIO.new("abc"), filename: asset.filename, content_type: asset.content_type)
    asset.save!

    assert_difference("PersonalFinance::DocumentConversion.count", -1) do
      assert_difference("PersonalFinance::DocumentAsset.count", -1) do
        delete finance_document_conversion_path(@conversion)
      end
    end

    assert_redirected_to finance_document_conversions_path
    follow_redirect!
    assert_select ".flash", text: /kaynak PDF ve çıkarılan görseller silindi/
  end

  test "queues reprocessing with the selected options" do
    old_asset = @conversion.assets.build(filename: "old.png", content_type: "image/png", byte_size: 3, width: 100, height: 100, page_number: 1)
    old_asset.file.attach(io: StringIO.new("old"), filename: old_asset.filename, content_type: old_asset.content_type)
    old_asset.save!
    assert_enqueued_with(job: PersonalFinance::PdfDocumentConversionJob, args: [@conversion.id, "inline"]) do
      post reprocess_finance_document_conversion_path(@conversion), params: {annotation_mode: "inline", conversion_options: {extract_images_enabled: "0", image_quality: "maximum"}}
    end

    assert_redirected_to finance_document_conversion_path(@conversion)
    assert_predicate @conversion.reload, :processing?
    assert_equal false, @conversion.conversion_options["extract_images_enabled"]
    assert_equal "maximum", @conversion.conversion_options["image_quality"]
  end

  test "shows an auto-refreshing processing state" do
    @conversion.processing!

    get finance_document_conversion_path(@conversion)

    assert_response :success
    assert_select "[data-conversion-status][data-status-url='#{finance_document_conversion_path(@conversion, format: :json)}']"
    get finance_document_conversion_path(@conversion, format: :json)
    assert_equal({"status" => "processing"}, response.parsed_body)
  end

  test "explains a failed conversion and offers a retry" do
    @conversion.fail!("encrypted")

    get finance_document_conversion_path(@conversion)

    assert_select "[data-conversion-status]", count: 0
    assert_select "[role=alert]", text: /parola/
    assert_select "form[action='#{reprocess_finance_document_conversion_path(@conversion)}']"
    get finance_document_conversion_path(@conversion, locale: :en)
    assert_select "[role=alert]", text: /password/
  end

  test "a conversion whose job was lost fails instead of processing forever" do
    @conversion.update!(status: "processing")
    get finance_document_conversion_path(@conversion, format: :json)
    assert_equal "processing", response.parsed_body["status"]

    @conversion.update_columns(updated_at: 1.hour.ago)
    get finance_document_conversion_path(@conversion, format: :json)
    assert_equal "failed", response.parsed_body["status"]
  end

  test "explains rejected uploads in the user's language" do
    {not_pdf: Rack::Test::UploadedFile.new(StringIO.new("plain"), "application/pdf", original_filename: "fake.pdf"), missing_file: nil}.each do |error, upload|
      %i[tr en].each do |locale|
        post finance_document_conversions_path(locale: locale), params: {pdf_file: upload}.compact
        assert_response :unprocessable_entity
        assert_select ".form-errors li", text: I18n.t("document_conversions.errors.#{error}", locale: locale)
      end
    end
  end

  test "exports carry the composed file name, the right type and unix line endings" do
    upload = Rack::Test::UploadedFile.new(StringIO.new("%PDF-small"), "application/pdf", original_filename: "Özgür çalışma.pdf".unicode_normalize(:nfd))
    post finance_document_conversions_path, params: {pdf_file: upload}
    conversion = PersonalFinance::DocumentConversion.order(:created_at).last
    assert_equal "Özgür çalışma.pdf", conversion.source_filename
    conversion.complete!(markdown_content: "# Saved")

    {zip: "application/zip", html: "text/html"}.each do |format, type|
      sent = nil
      client = Object.new
      client.define_singleton_method(:export) { |_format, **arguments| (sent = arguments) && "exported" }
      PdfConversionClient.stub(:new, client) do
        post public_send(:"export_#{format}_finance_document_conversion_path", conversion), params: {markdown_content: "# A\r\n\r\nB"}
      end
      assert_equal ["exported", type, "# A\n\nB"], [response.body, response.media_type, sent[:markdown_content]]
      assert_includes response.headers["Content-Disposition"], "attachment; filename=\"Ozgur calisma.#{format}\""
      assert_includes response.headers["Content-Disposition"], ERB::Util.url_encode("Özgür çalışma.#{format}")
    end
  end
end
