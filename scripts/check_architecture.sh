#!/usr/bin/env bash
set -euo pipefail

echo "== Checking Phase 1 architectural boundaries =="

# 1. Shared must remain minimal and independent of Features / Infrastructure / App
if grep -rnE "import (Reading|Writing|Knowledge|Memory|Library)" Shared/ 2>/dev/null; then
  echo "ERROR: Shared/ must not import feature modules."
  exit 1
fi

# 2. Reading and Writing must not reference App views directly
if grep -rnE "PrototypeHubView|PrototypeApp" Features/ Shared/ Infrastructure/ 2>/dev/null; then
  echo "ERROR: Features/Shared/Infrastructure must not depend on App/."
  exit 1
fi

# 3. Verify no placeholder 'Foundation' module shadows Apple Foundation
if [ -d "Foundation" ]; then
  echo "ERROR: Directory 'Foundation/' conflicts with Swift Foundation framework (see ADR-001)."
  exit 1
fi

# 4. Verify predicted touches are never marked Codable/persisted in StrokeModel
if grep -rnE "predictedTouches.*Codable" Features/Writing/ 2>/dev/null; then
  echo "ERROR: Predicted touches must not be persisted (see Design Doc 11.4)."
  exit 1
fi

echo "Architecture boundary checks PASSED."
