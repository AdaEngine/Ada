# Provider Decisions

The [GitHub REST API supports CORS](https://docs.github.com/en/rest/using-the-rest-api/using-cors-and-jsonp-to-make-cross-origin-requests). The browser uses the fixed API host and pinned object IDs. Public reads use anonymous access until authorization is needed.

The [Git Trees endpoint](https://docs.github.com/en/rest/git/trees#get-a-tree) may truncate recursive trees. Read bounded non-recursive subtrees from the pinned root; reject partial results. The [commit mutation](https://docs.github.com/en/graphql/reference/commits#createcommitonbranch) atomically applies multiple file changes with an expected head. The [PR endpoint](https://docs.github.com/en/rest/pulls/pulls#create-a-pull-request) accepts a draft PR. Existing head/base PR lookup handles repeated requests safely.

The [GitHub App web flow](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-a-user-access-token-for-a-github-app) needs a server-held client secret. Use PKCE S256 and state per browser popup. The sole Cloud call transports OAuth fields. Discard refresh tokens and hold the short-lived access token in the browser module.
