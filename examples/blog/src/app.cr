require "runcobo"
require "pg"
require "./persistence/generated/queries"

Runcobo.i18n(default: :en, available: [:en, :"zh-CN"])

require "./actions/base_action"
require "./actions/admin_action"
require "./web/handlers"
require "./actions/**"
