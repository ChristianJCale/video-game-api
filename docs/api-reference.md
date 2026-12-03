# API reference

Base URL: `https://func-videogames-dev-001-fda9awdbawbddmeb.centralus-01.azurewebsites.net/api`

For setup, authentication details and example commands, see the [README](../README.md). The same contract in machine-readable form is `openapi.yaml`.

## Conventions

- Every endpoint needs the header `x-api-key: <your-api-key>`. The key is checked before anything else, so an unauthenticated request never reaches the database.
- Requests and responses are JSON. Send `Content-Type: application/json` with a body.
- The `{id}` in a path is a game's UUID. Any value that is not a valid UUID is treated like an unknown ID and returns `404`.
- The first request after a quiet period can take up to a minute while the database wakes. During that time the API may answer `503`; retrying after a short wait normally succeeds.

## The game object

```json
{
  "id": "3f2b8c1e-5a47-4d0e-9c1b-7a6e2d4f8b90",
  "title": "Hollow Knight",
  "developer": "Team Cherry",
  "releaseDate": "2017-02-24",
  "price": 14.99,
  "upcoming": false,
  "isFree": false,
  "validatedOn": "2026-11-24T18:30:00Z",
  "imageUrl": "https://example.com/images/hollow-knight.jpg"
}
```

### Fields you can send

| Field | Type | Required | Rules |
|---|---|---|---|
| `title` | string | yes | Not empty, at most 200 characters. |
| `developer` | string | yes | Not empty, at most 200 characters. |
| `releaseDate` | string | yes | A real date written `YYYY-MM-DD`. `2026-02-30` and `2026-13-01` are rejected. |
| `price` | number | yes | A number (not text, not `true`/`false`), 0 or more, at most 99,999,999.99, at most 2 decimal places. |
| `imageUrl` | string or `null` | no | Starts with `http://` or `https://`, at most 500 characters. |

### Fields the server controls

| Field | Meaning |
|---|---|
| `id` | A UUID generated on create, always lowercase. |
| `upcoming` | `true` when the release date is after today (UTC). Updated only by `PATCH /games/validate`. |
| `isFree` | `true` when the price is 0. Updated only by `PATCH /games/validate`. |
| `validatedOn` | UTC time of the last validation run, in the form `2026-11-24T18:30:00Z`, or `null` if the game has never been validated. |

Values sent for these fields are ignored. A newly created game starts with `upcoming: false`, `isFree: false` and `validatedOn: null`.

---

## `POST /games`: create a game

Creates a game and returns it with its new `id`.

**Request body:** the fields you can send (above).

```json
{
  "title": "Hollow Knight",
  "developer": "Team Cherry",
  "releaseDate": "2017-02-24",
  "price": 14.99,
  "imageUrl": "https://example.com/images/hollow-knight.jpg"
}
```

**Responses**

| Status | When |
|---|---|
| `201` | Created. The body is the full game object. |
| `400` | The body is not valid JSON, is not a JSON object, or a field is missing or invalid. |
| `401` | The API key is missing or wrong. |
| `500` / `503` | Server error / database unavailable. |

## `GET /games`: list all games

Returns an array of game objects, ordered by title, then release date, then ID. The array is empty if there are no games.

| Status | When |
|---|---|
| `200` | Success. |
| `401`, `500`, `503` | See [Errors](#errors). |

## `GET /games/{id}`: get one game

| Status | When |
|---|---|
| `200` | The body is the game object. |
| `401` | The API key is missing or wrong. |
| `404` | No game has that ID, or the ID is not a UUID. |
| `500` / `503` | Server error / database unavailable. |

## `PUT /games/{id}`: update a game

Replaces `title`, `developer`, `releaseDate` and `price`. These four are always required.

- `imageUrl` is optional: **leave it out** to keep the current image, or send **`null`** to clear it.
- `upcoming`, `isFree` and `validatedOn` are not changed. They are recalculated the next time validation runs.
- A game that does not exist returns `404` even if the body is also invalid.

| Status | When |
|---|---|
| `200` | The body is the updated game object. |
| `400` | The body is not valid JSON, or a field is missing or invalid. |
| `401` | The API key is missing or wrong. |
| `404` | No game has that ID, or the ID is not a UUID. |
| `500` / `503` | Server error / database unavailable. |

## `DELETE /games/{id}`: delete a game

```json
{
  "message": "Game deleted.",
  "id": "3f2b8c1e-5a47-4d0e-9c1b-7a6e2d4f8b90"
}
```

| Status | When |
|---|---|
| `200` | The game was deleted. |
| `401` | The API key is missing or wrong. |
| `404` | No game has that ID (deleting the same game twice returns `404` the second time). |
| `500` / `503` | Server error / database unavailable. |

---

## `PATCH /games/validate`: validate all games

Applies two rules to **every** game in one atomic database statement. No request body is needed.

1. If `releaseDate` is after today's date in UTC, `upcoming` becomes `true`.
2. If `price` is `0`, `isFree` becomes `true`.

Details worth knowing:

- **Both directions.** A flag whose condition no longer holds is set back to `false`, so flags cannot go stale.
- **"Today" is the UTC date.** A game released today is not upcoming.
- **`validatedOn`** is set on every game that was evaluated, to the same value as the `timestamp` in the response, rounded down to a whole second.
- **`updatedCount`** counts games whose `upcoming` or `isFree` value actually changed. A game that gains both flags in one run counts once. Running validation twice in a row returns `0` the second time.

**Response `200`**

```json
{
  "updatedCount": 3,
  "timestamp": "2026-11-24T18:30:00Z"
}
```

| Field | Type | Meaning |
|---|---|---|
| `updatedCount` | integer | Number of games whose flags changed in this run. |
| `timestamp` | string | UTC time of the run, ISO 8601 ending in `Z`. |

| Status | When |
|---|---|
| `200` | The run finished. |
| `401` | The API key is missing or wrong. |
| `500` / `503` | Server error / database unavailable. |

Each run writes the `ValidationTriggered` and `ValidationCompleted` custom events, plus one `GameMarkedUpcoming` or `GameMarkedFree` event for each game whose flag turned on.

---

## Errors

Every error is a JSON object with a single `error` message. Database details and stack traces are never returned; they are only written to the logs.

| Status | `error` message (example) | Meaning |
|---|---|---|
| `400` | `Request body must be valid JSON.` | The body could not be parsed. |
| `400` | `Missing required field(s): title, price.` | One or more required fields are missing or empty. |
| `400` | `'releaseDate' must be a valid date in YYYY-MM-DD format.` | A field failed a rule; the message names the field. |
| `401` | `Missing or invalid API key.` | The `x-api-key` header is missing or wrong. |
| `404` | `Game with id '<id>' not found.` | Unknown ID, or an ID that is not a UUID. |
| `500` | `Internal server error.` | An unexpected error. Details are in the logs. |
| `500` | `Server API key is not configured.` | The server could not read the key from Key Vault. It never lets a request through in this case. |
| `503` | `Database temporarily unavailable. Please try again.` | The database could not be reached, for example while it resumes after being idle. |
