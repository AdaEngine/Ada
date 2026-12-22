# Provide Cloud panels to the contributor workflow

The contributor quality job checks out website revision `dd33e1cb` and runs the website panel build when the WebUI profile applies. The sparse checkout excludes the site's prebuilt public assets. The job builds the panels at the path the WebUI build already resolves relative to the engine checkout. This keeps the panel path out of the environment inherited by the CLI tests.
