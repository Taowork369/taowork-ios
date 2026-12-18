#!/usr/bin/env bash
set -euo pipefail

TEAM_ID="${APPLE_TEAM_ID:-YOUR_TEAM_ID}"
EXPORT_METHOD="${EXPORT_METHOD:-ad-hoc}"
APP_PROFILE="${APP_PROVISIONING_PROFILE_NAME:-Tao work App}"
WIDGET_PROFILE="${WIDGET_PROVISIONING_PROFILE_NAME:-Tao work Widget}"
BUNDLE_ID="${BUNDLE_ID:-com.taowork.taowork}"

cat > ios/ExportOptions.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key>
  <string>${EXPORT_METHOD}</string>
  <key>teamID</key>
  <string>${TEAM_ID}</string>
  <key>compileBitcode</key>
  <false/>
  <key>stripSwiftSymbols</key>
  <true/>
  <key>uploadSymbols</key>
  <false/>
  <key>signingStyle</key>
  <string>manual</string>
  <key>provisioningProfiles</key>
  <dict>
    <key>${BUNDLE_ID}</key>
    <string>${APP_PROFILE}</string>
    <key>${BUNDLE_ID}.widget</key>
    <string>${WIDGET_PROFILE}</string>
  </dict>
</dict>
</plist>
EOF

echo "Generated ios/ExportOptions.plist (${EXPORT_METHOD}, ${TEAM_ID})"
