# Write endpoints

| Purpose | Method and resource | Notes |
|---|---|---|
| Update a work item | `PATCH wit/workitems/<id>` | content type `application/json-patch+json`. See the body below |
| Create a work item | `POST wit/workitems/$<type>` | same JSON-patch body. Write `<type>` in the local language, for example `$Task` or `$Bug` |
| Link two work items | `PATCH wit/workitems/<id>` | `add` to `/relations/-` with `rel` and the `url` of the other item |
| Work item comment | `POST wit/workItems/<id>/comments` | **preview** api-version |
| Create a pull request | `POST git/repositories/<repoId>/pullrequests` | `sourceRefName`, `targetRefName`, `title`, `description` |
| Update a pull request | `PATCH git/repositories/<repoId>/pullrequests/<id>` | title, description, `status`, `autoCompleteSetBy` |
| PR comment | `POST git/repositories/<repoId>/pullrequests/<id>/threads` | a new thread with one comment |
| Reviewer or vote | `PUT git/repositories/<repoId>/pullrequests/<id>/reviewers/<reviewerId>` | `vote`: 10 approve, 5 approve with suggestions, 0 reset, -5 wait for author, -10 reject |
| Queue a build | `POST build/builds` | body with `definition.id` and `sourceBranch` |

Work item update body. Build `$headers` as in "Transport and auth", in the same call:

```powershell
$body = ConvertTo-Json -Depth 5 @(
    @{ op = 'test'; path = '/rev'; value = $rev }
    @{ op = 'replace'; path = '/fields/Microsoft.VSTS.Scheduling.RemainingWork'; value = 0.5 }
)
Invoke-RestMethod -Method Patch -Uri $uri -Headers $headers -TimeoutSec 30 `
    -ContentType 'application/json-patch+json' -Body $body
```

- The `test` operation on `/rev` makes the server refuse the write when someone else changed the
  item after your `GET`. On that error, `GET` the item again and report the conflict. Do not retry
  the write by yourself.
- Use `add` for a field that has no value yet, and `replace` for a field that has a value.
- Pass the list to `ConvertTo-Json` as an argument, not through the pipeline. The pipeline turns a
  list with one item into an object, and the server refuses a body that is not a list.
- Field values in the local language, such as a state name, must match the server exactly. `GET`
  the allowed values first when you are not sure.
