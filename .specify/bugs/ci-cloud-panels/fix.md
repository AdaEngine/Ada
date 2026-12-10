# Provide Cloud panels to the contributor workflow

The contributor quality job checks out website revision `dd33e1cb` and runs the website panel build when the WebUI profile applies. The sparse checkout excludes the site's prebuilt public assets. The quality job passes the resulting `dist-panels` directory to the existing WebUI build through `ADA_CLOUD_PANELS_DIST`.
