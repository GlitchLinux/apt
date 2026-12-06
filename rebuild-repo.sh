#!/bin/bash
# Rebuild the Glitch Linux apt repo index + re-sign Release.
# Run on Contabo as root (or a user able to write /var/www and use the repo key).
#
#   cd /var/www/glitchlinux.com/apt && ./rebuild-repo.sh
#
# After it finishes, clients pick up changes with:  sudo apt-get update
set -e

REPO="/var/www/glitchlinux.com/apt"
DIST="$REPO/dists/stable"
COMP="main"
BINDIR="$DIST/$COMP/binary-all"
GPGKEY="3957AA6F4BBE299C"        # Glitch Linux repo signing key

cd "$REPO"

echo "==> Scanning pool/ -> $COMP/binary-all/Packages"
mkdir -p "$BINDIR"
# Paths in Packages must be relative to the repo root (pool/...), so scan from here.
dpkg-scanpackages --multiversion pool/"$COMP" /dev/null > "$BINDIR/Packages"
gzip -9c "$BINDIR/Packages" > "$BINDIR/Packages.gz"
echo "    packages indexed: $(grep -c '^Package:' "$BINDIR/Packages")"

echo "==> Generating Release (preserving existing metadata fields)"
# Pull the descriptive fields from the current Release so nothing drifts.
get() { grep -m1 "^$1:" "$DIST/Release" 2>/dev/null | cut -d' ' -f2- ; }
ORIGIN="$(get Origin)";      [ -z "$ORIGIN" ] && ORIGIN="Glitch Linux"
LABEL="$(get Label)";        [ -z "$LABEL" ] && LABEL="Glitch Linux Custom Repository"
SUITE="$(get Suite)";        [ -z "$SUITE" ] && SUITE="stable"
CODENAME="$(get Codename)";  [ -z "$CODENAME" ] && CODENAME="glitch-custom"
VERSION="$(get Version)";    [ -z "$VERSION" ] && VERSION="1.0"
ARCHES="$(get Architectures)"; [ -z "$ARCHES" ] && ARCHES="amd64 arm64 all"
DESC="$(get Description)";    [ -z "$DESC" ] && DESC="Custom Glitch Linux tools and utilities"

cat > "$DIST/Release" <<EOF
Origin: $ORIGIN
Label: $LABEL
Suite: $SUITE
Codename: $CODENAME
Version: $VERSION
Architectures: $ARCHES
Components: $COMP
Description: $DESC
Date: $(date -Ru | sed 's/\+0000/UTC/')
EOF

# Append the checksum blocks for every index file.
apt-ftparchive release \
  -o APT::FTPArchive::Release::Origin="$ORIGIN" \
  -o APT::FTPArchive::Release::Label="$LABEL" \
  -o APT::FTPArchive::Release::Suite="$SUITE" \
  -o APT::FTPArchive::Release::Codename="$CODENAME" \
  -o APT::FTPArchive::Release::Version="$VERSION" \
  -o APT::FTPArchive::Release::Architectures="$ARCHES" \
  -o APT::FTPArchive::Release::Components="$COMP" \
  -o APT::FTPArchive::Release::Description="$DESC" \
  "$DIST" > "$DIST/Release.tmp"
mv "$DIST/Release.tmp" "$DIST/Release"

echo "==> Signing Release (you will be prompted for the key passphrase)"
rm -f "$DIST/Release.gpg" "$DIST/InRelease"
gpg --default-key "$GPGKEY" --batch --yes -abs  -o "$DIST/Release.gpg" "$DIST/Release"
gpg --default-key "$GPGKEY" --batch --yes --clearsign -o "$DIST/InRelease" "$DIST/Release"

echo "==> Fixing ownership/permissions for web serving"
chown -R www-data:www-data "$DIST" "$REPO/pool" 2>/dev/null || true
chmod -R a+rX "$DIST" "$REPO/pool" 2>/dev/null || true

echo ""
echo "=== DONE ==="
echo "Indexed packages:"
grep '^Package:' "$BINDIR/Packages" | sed 's/^/  /'
echo ""
echo "Verify the remaster is present:"
grep -A1 '^Package: l3afpad-remaster' "$BINDIR/Packages" || echo "  !! l3afpad-remaster NOT found in index"
echo ""
echo "Clients now run:  sudo apt-get update  &&  sudo apt-get install l3afpad-remaster"
