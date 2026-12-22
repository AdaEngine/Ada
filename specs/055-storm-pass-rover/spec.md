# Storm Pass · Field wear

This improvement updates the live rover in [Highlands](../054-storm-pass-highlands/spec.md). Keep the orange six-wheel survey vehicle recognisable. It has spent a season on rocky tracks and in glacial streams and is still in regular service.

![Material study of the left wheels and bodywork](finish-concept.png)

The study is a generated paint-over of the 26-second Highlands frame. It guides material contrast, edge detail and the amount of wear. The player draws the actual moving rover. The image is for review only.

## User scenarios and testing

1. **Ride beside the wheels (P1).** In the 24–30 second shot, follow the tread into the ford. Dark rubber, scuffed tread shoulders, the machined rim and the fasteners each catch different amounts of light. Mud gathers in recesses while enough of the sidewall stays visible to read the moulded rings.
2. **Inspect the body (P1).** In free flight, press 5 and Space, then rise alongside the fender. Soft sky reflections travel over satin orange paint and graphite steel. Small chips, scratches, exposed metal and sparse reddish oxide stay anchored to the panels as the eye moves. Broader wet glints appear after immersion and in rain.

## Requirements and ownership

- **FR-001.** Give the orange finish a restrained metallic sheen. Keep the colour dominant. Give bare steel, hubs and fasteners a cooler, stronger, rough reflection. Keep lamps emissive. Avoid mirror chrome and a uniform gloss across the vehicle.
- **FR-002.** Give all six tyres a rounded charcoal sidewall, moulded relief, rubber grain, worn tread edges and broad grazing highlights. Retain the wheel centres, contact radius, suspension travel and clearance. Separate the rim and lug fasteners from rubber.
- **FR-003.** Concentrate permanent wear around exposed edges, fasteners, seams and the lower body. Keep most paint intact. Restrict rust to exposed metal. Preserve moving mud, wash-off, spray and the existing rain cycle. Permanent details rotate with each wheel or follow the chassis and remain after the ford. Avoid repeating stamps, flickering highlights and sliding patterns.
- **FR-004.** Keep the shot timings, presets, lamp visibility, terrain, water and weather. Apply the finish in playback, flight, stills and takes. Retain offline operation and deterministic capture. Visual quality takes priority. No new FPS target or measurement is requested.

The Swift showcase owns the vehicle geometry and shading in Rover.swift and StormShader.swift. The current shared highlight and brown deposits obscure the differences between materials. Distinguish the surfaces locally and retain the existing lighting and mud timeline. A global colour grade would affect the landscape. Keep the engine APIs, Studio snapshot and asset dependencies unchanged. Target the existing SAGA desktop backends, recording unavailable platform checks.

## Success criteria

- **SC-001.** Compare the same camera at 26 seconds with Highlands and the study. Inspect both sides in paused flight. The rubber stays dark while rim edges, bolts and scattered paint chips catch light. Check for local rust in the close view and a readable orange silhouette at 16, 22 and 36 seconds.
- **SC-002.** Watch a full wheel turn, entry into the water and rain. Check mud, fixed wear, bevels, contact, reflection and lamp behaviour. Verify repeatable seeks against the take and rerun the showcase tests including suspension and beacon checks. Supply close comparisons, the updated film and a playable build.

## Documentation

Update Showcases/StormPass/README.md and Sources/AdaEngine/AdaEngine.docc/Articles/3D/StormPass.md with the inspection controls and material behaviour. Verify the AdaEngine.md topic, DocC build, offline catalog, flight preset 5 and the 26-second still example.
