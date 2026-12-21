# Writes the welcome page that `cobo dev` shows to website/public/welcome-page.html,
# where the Installation guide embeds it. Run it after changing the welcome page;
# spec/welcome_page_spec.cr fails until the committed copy matches.
#
#   crystal run scripts/welcome_page.cr
require "http/server"
require "../src/runcobo/version"
require "../src/runcobo/welcome_page"

path = File.join(__DIR__, "../website/public/welcome-page.html")
File.write(path, Runcobo::WelcomePage.embeddable_html)
puts "Wrote #{path}"
