# Read the compiled descriptor from `buf build -o -#format=json`.
# Each client name must resolve to at most one app, even across enum values.
def uuid_v5:
  test("\\A[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\\z"; "i");

def aliases:
  .name as $name
  | .options["[motif.extension.v1.enum_value]"].reportedApp as $app
  | if .number == 0 then
      if $app != null then error("\($name) must not declare an app") else empty end
    elif (($app.displayName // "") | test("\\S") | not) or ($app.clientNameUuids | length) == 0 then
      error("\($name) requires a display name and at least one client name UUID")
    else
      $app.clientNameUuids[]
      | if uuid_v5 then {id: ascii_downcase, name: $name}
        else error("\($name) has an invalid UUIDv5: \(.)") end
    end;

first(.file[] | select(.package == "motif.api.v1") | .enumType[]? | select(.name == "McpApp"))
// error("Missing motif.api.v1.McpApp")
| [.value[] | aliases]
| group_by(.id)
| map(select(length > 1) | "\(.[0].id) in \(map(.name) | join(", "))")
| if length > 0 then error("Repeated MCP client name UUIDs: \(join("; "))")
  else "MCP app labels and client name UUIDs are valid." end
