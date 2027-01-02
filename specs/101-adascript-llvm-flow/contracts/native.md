# Private native contract
Public entry and cleanup remain C11. The private control-flow path can use runtime context for loop tests, logical calls, failures and range services. Errors terminate execution without fallback. Unproved bodies keep the existing checked path. Both generators report call sites and share the inline policy.
