# Data model

- Workload.scene selects Firefly Current or Orbital Foundry. Workload.load selects standard or stress. The same seed, input route and simulation time produce the same formation. Counts follow the table in the spec.
- Run transitions from waiting to warmup, measuring and complete, or invalid with a reason. Run.samples contains strictly increasing completed canvas timestamps in milliseconds. Retain the starting count and resolution. A lost surface, exception, hidden document, size or workload change cancels measurement.
- Report pairs the environment and workload with elapsed time, completions, rate, interval percentiles and long frames. Failed runs have no score.
