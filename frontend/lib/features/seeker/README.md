# Job seeker pages

Signed-in pages use the seeker API with the current access token. Preview sessions show a sign-in message and do not use local resume files.

| File | Purpose |
|---|---|
| `seeker_api.dart` | Authenticated requests and saved-data providers |
| `seeker_overview_page.dart` | Resume, plan, step and practice counts |
| `seeker_pages.dart` | Resume profile, learning roadmap and interview preparation |

Resume analysis and coaching reuse the widgets in `../testing/` with the signed-in API prefix. Profile comparisons read the latest completed analysis by default. Only checked fields are saved when the person confirms them.

Step completion sends `steps_version` as the request body's `version`. It advances progress without changing the source version used by pending practice preparation.
