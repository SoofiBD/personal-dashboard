# Shows a field's own message right under it; the default wrapper only marks the field.
ActionView::Base.field_error_proc = proc do |html_tag, instance|
  next html_tag if html_tag.start_with?("<label") || html_tag.match?(/type="(radio|checkbox)"/)

  helpers = ActionController::Base.helpers
  message = helpers.tag.p(Array(instance.error_message).first, class: "field-error")
  helpers.tag.div(helpers.safe_join([html_tag, message]), class: "field_with_errors")
end
