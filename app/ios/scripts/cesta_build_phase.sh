#!/bin/sh
# Xcode build phase for the Runner target (after Flutter's "Thin Binary").
#
# 1. Bundles Runner/Firebase/<flavor>/GoogleService-Info.plist (falling back to
#    Runner/GoogleService-Info.plist when CESTA_FLAVOR is unset). infra/auth-setup.sh
#    writes it from Terraform; without it the app builds but Firebase fails at
#    startup. Copying it here keeps it out of the Xcode project file.
# 2. Injects Google Sign-In's GIDClientID and CFBundleURLTypes (REVERSED_CLIENT_ID)
#    into the built Info.plist from the flavor's GoogleService-Info.plist so the
#    git-tracked Info.plist stays environment-agnostic.
# 3. Debug builds only (Debug, Debug-dev, Debug-prod): lets the app reach a backend
#    on your Mac over plain HTTP by its Bonjour name (http://<name>.local:8080).
#    Flutter's HTTP client on iOS only honours NSAllowsArbitraryLoads and
#    NSExceptionDomains, so this adds an exception for the "local" domain.
#    Release and Profile builds are untouched.
set -eu

PLIST="$TARGET_BUILD_DIR/$INFOPLIST_PATH"
BUDDY=/usr/libexec/PlistBuddy
FLAVOR="${CESTA_FLAVOR:-}"

if [ -n "$FLAVOR" ]; then
  FIREBASE_CONFIG="$SRCROOT/Runner/Firebase/$FLAVOR/GoogleService-Info.plist"
else
  FIREBASE_CONFIG="$SRCROOT/Runner/GoogleService-Info.plist"
fi

if [ -f "$FIREBASE_CONFIG" ]; then
  cp "$FIREBASE_CONFIG" "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/GoogleService-Info.plist"

  CLIENT_ID=$("$BUDDY" -c "Print :CLIENT_ID" "$FIREBASE_CONFIG" 2>/dev/null || true)
  if [ -n "$CLIENT_ID" ]; then
    "$BUDDY" -c "Delete :GIDClientID" "$PLIST" 2>/dev/null || true
    "$BUDDY" -c "Add :GIDClientID string $CLIENT_ID" "$PLIST"
  fi

  REVERSED_CLIENT_ID=$("$BUDDY" -c "Print :REVERSED_CLIENT_ID" "$FIREBASE_CONFIG" 2>/dev/null || true)
  if [ -n "$REVERSED_CLIENT_ID" ]; then
    "$BUDDY" -c "Delete :CFBundleURLTypes" "$PLIST" 2>/dev/null || true
    "$BUDDY" -c "Add :CFBundleURLTypes array" "$PLIST"
    "$BUDDY" -c "Add :CFBundleURLTypes:0 dict" "$PLIST"
    "$BUDDY" -c "Add :CFBundleURLTypes:0:CFBundleTypeRole string Editor" "$PLIST"
    "$BUDDY" -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes array" "$PLIST"
    "$BUDDY" -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string $REVERSED_CLIENT_ID" "$PLIST"
  fi
else
  echo "warning: $FIREBASE_CONFIG is missing; run infra/auth-setup.sh ${FLAVOR:-dev}. Sign-in won't work."
fi

case "$CONFIGURATION" in
  Debug*)
    "$BUDDY" -c "Delete :NSAppTransportSecurity:NSExceptionDomains:local" "$PLIST" 2>/dev/null || true
    "$BUDDY" -c "Add :NSAppTransportSecurity dict" "$PLIST" 2>/dev/null || true
    "$BUDDY" -c "Add :NSAppTransportSecurity:NSExceptionDomains dict" "$PLIST" 2>/dev/null || true
    "$BUDDY" -c "Add :NSAppTransportSecurity:NSExceptionDomains:local dict" \
      -c "Add :NSAppTransportSecurity:NSExceptionDomains:local:NSIncludesSubdomains bool true" \
      -c "Add :NSAppTransportSecurity:NSExceptionDomains:local:NSExceptionAllowsInsecureHTTPLoads bool true" \
      "$PLIST"
    ;;
esac
