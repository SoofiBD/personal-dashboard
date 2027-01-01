# Be sure to restart your server when you modify this file.

# Define an application-wide content security policy.
# See the Securing Rails Applications Guide for more information:
# https://guides.rubyonrails.org/security.html#content-security-policy-header

Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.font_src :self, "https://fonts.gstatic.com"
    policy.img_src :self, :data
    policy.object_src :none
    policy.script_src :self, "https://cdn.jsdelivr.net"
    policy.style_src :self, "https://fonts.googleapis.com"
    policy.connect_src :self
    policy.base_uri :none
    policy.frame_ancestors :none
    policy.form_action :self
    policy.frame_src :none
    policy.manifest_src :self
    # Safari upgrades http://localhost too, which breaks every asset in development.
    policy.upgrade_insecure_requests Rails.env.production?
  end

  config.content_security_policy_nonce_generator = ->(request) { request.session[:csp_nonce] ||= SecureRandom.base64(32) }
  config.content_security_policy_nonce_directives = %w[script-src style-src]
end
