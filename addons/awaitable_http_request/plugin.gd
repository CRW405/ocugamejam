@tool
extends EditorPlugin


func _enter_tree() -> void:
	add_custom_type("AwaitableHTTPRequest", "HTTPRequest", preload("awaitable_http_request.gd"), null)
	add_custom_type("HTTPResult", "RefCounted", preload("http_result.gd"), null)


func _exit_tree() -> void:
	remove_custom_type("AwaitableHTTPRequest")
	remove_custom_type("HTTPResult")
