class_name HTTPResult
extends RefCounted
## A dataclass returned by [method AwaitableHTTPRequest.async_request].
## Source: https://github.com/Swarkin/Godot-AwaitableHTTPRequest

var _error: Error
var _result: HTTPRequest.Result
var status: int
var headers: Dictionary
var bytes: PackedByteArray

## Checks whether the HTTP request succeeded (transport-level, not HTTP status).
func success() -> bool:
	return _error == OK and _result == HTTPRequest.RESULT_SUCCESS

## Checks whether the [member status] is between 200 and 299 (inclusive).
func status_ok() -> bool:
	return status >= 200 and status < 300

## Checks whether the [member status] is between 400 and 599 (inclusive).
func status_err() -> bool:
	return status >= 400 and status < 600

## The response body as a UTF-8 [String].
func body_as_string() -> String:
	return bytes.get_string_from_utf8()

## Attempt to parse the response body as JSON. Returns null on failure.
func body_as_json() -> Variant:
	return JSON.parse_string(body_as_string())

static func _from_error(err: Error) -> HTTPResult:
	var h := HTTPResult.new()
	h._error = err
	return h

@warning_ignore("unsafe_cast")
static func _from_array(a: Array) -> HTTPResult:
	var h := HTTPResult.new()
	h._result = a[0] as HTTPRequest.Result
	h.status = a[1] as int
	h.headers = _headers_to_dict(a[2] as PackedStringArray)
	h.bytes = a[3] as PackedByteArray
	return h

static func _headers_to_dict(headers_arr: PackedStringArray) -> Dictionary:
	var dict := {}
	for h in headers_arr:
		var split := h.split(":", true, 1)
		if split.size() == 2:
			dict[split[0].to_lower()] = split[1].strip_edges()
	return dict
