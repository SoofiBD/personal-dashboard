module PreviousPage
  private

  # A form that failed validation is shown at a URL with no GET page (POST /session), so check before going back.
  def redirect_to_previous_page(fallback, **options)
    Rails.application.routes.recognize_path(URI.parse(request.referer.to_s).path)
    redirect_back(fallback_location: fallback, **options)
  rescue ActionController::RoutingError, URI::InvalidURIError
    redirect_to(fallback, **options)
  end
end
