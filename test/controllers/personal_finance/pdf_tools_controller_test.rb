require "test_helper"
require "minitest/mock"

class PersonalFinance::PdfToolsControllerTest < PersonalFinance::IntegrationTest
  setup do
    User.dashboard_owner.update!(onboarded_at: Time.current)
  end

  test "renders the dashboard-native PDF tools page" do
    with_stirling("200", '{"status":"UP"}') { get finance_pdf_tools_path }

    assert_response :success
    assert_select "h1", text: "PDF araçları"
    %w[add-text merge-pdfs compress-pdf ocr-pdf sign].each { |tool| assert_select "a[href='/pdf-editor/#{tool}']" }
  end

  test "hides the tool links while the PDF service is down" do
    Net::HTTP.stub(:start, ->(*, **) { raise Errno::ECONNREFUSED }) { get finance_pdf_tools_path }

    assert_response :success
    assert_select "a[href^='/pdf-editor']", count: 0
    assert_select "[role=status]", text: /yanıt vermiyor/
  end

  test "renders the PDF tools page in English" do
    get finance_pdf_tools_path(locale: :en)

    assert_response :success
    assert_select "h1", text: "PDF tools"
  end

  test "opens the PDF workspace before finance onboarding is complete" do
    User.dashboard_owner.update!(onboarded_at: nil)

    get finance_pdf_tools_path

    assert_response :success
    assert_select "h1", text: "PDF araçları"
  end

  private

  def with_stirling(code, body, &block)
    response = Net::HTTPOK.new("1.1", code, "OK")
    response.instance_variable_set(:@read, true)
    response.body = body
    Net::HTTP.stub(:start, ->(*, **) { response }, &block)
  end
end
