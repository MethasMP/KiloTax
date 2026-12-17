# Standard: Prototype-to-Code Mode Parity

Before implementing any UI redesign or multi-state prototype in Flutter:
1. **Trace Every Mode to Its Leaf Widget:** List every mode/state from the prototype (e.g., CPK, Logbook, Live Driving, Empty) and trace all delegated child widgets (such as `HomeTelemetryCapsule` -> `DrivingLiveTicker`) before finalizing the plan or dispatching Swarm workers.
2. **Enforce Parity in One Test Suite:** Add or update `testWidgets` assertions covering every redesigned mode in the screen's primary test file so no state is left unverified.
