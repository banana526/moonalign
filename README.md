# MoonAlign

Pure MoonBit. Match each event to a reading in the same group using signed 64-bit timestamps. Keep payloads in the caller's own arrays and return original row positions.

Development plan

- Define exact, duplicate and tolerance semantics first.
- Compare sorted scans and reusable random-access indexes against independent oracles.
- Validate multi-batch behavior, boundary arithmetic and downstream reuse.
- Distribute source only.
