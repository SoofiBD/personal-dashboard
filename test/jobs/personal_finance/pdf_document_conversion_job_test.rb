require "test_helper"

class PersonalFinance::PdfDocumentConversionJobTest < ActiveJob::TestCase
  setup do
    @conversion = PersonalFinance::DocumentConversion.create!(user: User.dashboard_owner, source_filename: "report.pdf")
    @conversion.source_pdf.attach(io: StringIO.new("%PDF-test"), filename: "report.pdf", content_type: "application/pdf")
    @conversion.processing!
  end

  test "stores the worker result and replaces old assets" do
    old_asset = @conversion.assets.build(filename: "old.png", content_type: "image/png", byte_size: 3, width: 100, height: 100, page_number: 1)
    old_asset.file.attach(io: StringIO.new("old"), filename: old_asset.filename, content_type: old_asset.content_type)
    old_asset.save!
    result = {
      markdown_content: "# Converted",
      processing_stats: {"page_count" => 2},
      assets: [{"filename" => "img_p2_1.png", "content_type" => "image/png", "data_base64" => Base64.strict_encode64("new"), "width" => 200, "height" => 120, "page" => 2}]
    }
    client = Class.new do
      attr_reader :arguments
      define_method(:initialize) { |conversion_result| @conversion_result = conversion_result }
      define_method(:convert) { |**arguments|
        @arguments = arguments
        @conversion_result
      }
    end.new(result)

    PdfConversionClient.singleton_class.define_method(:new) { client }
    begin
      PersonalFinance::PdfDocumentConversionJob.perform_now(@conversion.id, "inline")
    ensure
      PdfConversionClient.singleton_class.remove_method(:new)
    end

    assert_predicate @conversion.reload, :completed?
    assert_equal "# Converted", @conversion.markdown_content
    assert_equal ["img_p2_1.png"], @conversion.assets.pluck(:filename)
    assert_equal "new", @conversion.assets.first.file.download
    assert_equal "inline", client.arguments[:annotation_mode]
    assert_equal "%PDF-test", client.arguments[:pdf_data]
  end

  test "every failure ends processing with a translatable code" do
    bad_image = {markdown_content: "# A", processing_stats: {}, assets: [{"filename" => "a.png"}]}
    bad_record = {markdown_content: "# A", processing_stats: {}, assets: [{"filename" => "../a.png", "content_type" => "image/png", "data_base64" => "bmV3", "width" => 1, "height" => 1, "page" => 1}]}
    {
      "no_text" => ->(**) { raise PdfConversionClient::Error.new(:no_text) },
      "internal" => ->(**) { bad_image },
      "internal " => ->(**) { bad_record },
      "internal  " => ->(**) { raise "unexpected" }
    }.each do |code, convert|
      @conversion.update!(status: "processing", error_message: nil)
      client = Object.new
      client.define_singleton_method(:convert, &convert)
      PdfConversionClient.stub(:new, client) do
        assert_raises(StandardError) { PersonalFinance::PdfDocumentConversionJob.perform_now(@conversion.id, "both") }
      end
      assert_equal ["failed", code.strip], @conversion.reload.then { |c| [c.status, c.error_message] }
      assert I18n.exists?("document_conversions.errors.#{code.strip}", :tr) && I18n.exists?("document_conversions.errors.#{code.strip}", :en)
    end
  end
end
