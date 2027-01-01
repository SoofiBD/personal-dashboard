require "test_helper"

class ServiceWorkerCacheTest < ActiveSupport::TestCase
  test "service worker stores nothing and never answers uploads, page loads or downloads" do
    source = Rails.root.join("public/service-worker.js").read

    assert_no_match(/addEventListener\("fetch"|respondWith|cache\.add/, source)
    assert_includes source, "caches.delete"
  end
end
