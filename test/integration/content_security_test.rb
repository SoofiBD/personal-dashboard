require "test_helper"

class ContentSecurityTest < ActiveSupport::TestCase
  # The policy blocks style attributes, so a width or color set that way silently never shows.
  test "views carry no inline style attributes" do
    offenders = Rails.root.glob("app/{views,helpers}/**/*.{erb,rb}").select { |file| file.read.match?(/\bstyle(=|: *["'])/) }

    assert_empty offenders.map { |file| file.relative_path_from(Rails.root).to_s }
  end
end
