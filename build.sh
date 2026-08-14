#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:-${RDKIT_VERSION:-2026.03.5}}"
VERSION_UNDERSCORE="${VERSION//./_}"
UPSTREAM_REF="${RDKIT_REF:-Release_${VERSION_UNDERSCORE}}"
BOOST_VERSION="${BOOST_VERSION:-1.81.0}"
BOOST_UNDERSCORE="${BOOST_VERSION//./_}"
WORK_ROOT="${WORK_ROOT:-$PWD/work}"
SOURCE_DIR="${RDKIT_SOURCE_DIR:-$WORK_ROOT/rdkit-${UPSTREAM_REF}}"
BUILD_DIR="${RDKIT_BUILD_DIR:-$SOURCE_DIR/build}"
BOOST_ROOT="${BOOST_ROOT:-$WORK_ROOT/boost-${BOOST_VERSION}}"
DIST_DIR="${DIST_DIR:-$PWD/dist}"
PARALLELISM="${CMAKE_BUILD_PARALLEL_LEVEL:-2}"
PACKAGE_ROOT="$WORK_ROOT/package-root"
ROOT_NAME="rdkit-${UPSTREAM_REF}"

mkdir -p "$WORK_ROOT" "$DIST_DIR"

if [[ ! -d "$BOOST_ROOT/lib/cmake/Boost-${BOOST_VERSION}" ]]; then
  BOOST_ARCHIVE="$WORK_ROOT/boost_${BOOST_UNDERSCORE}.tar.gz"
  BOOST_URL="${BOOST_URL:-https://archives.boost.io/release/${BOOST_VERSION}/source/boost_${BOOST_UNDERSCORE}.tar.gz}"
  curl --fail --location --retry 3 --retry-delay 2 "$BOOST_URL" --output "$BOOST_ARCHIVE"
  rm -rf "$WORK_ROOT/boost_${BOOST_UNDERSCORE}"
  tar -xzf "$BOOST_ARCHIVE" -C "$WORK_ROOT"
  (
    cd "$WORK_ROOT/boost_${BOOST_UNDERSCORE}"
    ./bootstrap.sh --with-libraries=serialization,iostreams --prefix="$BOOST_ROOT"
    ./b2 -j"$PARALLELISM" variant=release link=shared runtime-link=shared \
      threading=multi cxxflags=-fPIC install
  )
fi

if [[ ! -d "$SOURCE_DIR/Code" ]]; then
  RDKit_ARCHIVE="$WORK_ROOT/rdkit-${UPSTREAM_REF}.tar.gz"
  SOURCE_URL="${RDKIT_SOURCE_URL:-https://github.com/rdkit/rdkit/archive/refs/tags/${UPSTREAM_REF}.tar.gz}"
  curl --fail --location --retry 3 --retry-delay 2 "$SOURCE_URL" --output "$RDKit_ARCHIVE"
  rm -rf "$SOURCE_DIR"
  tar -xzf "$RDKit_ARCHIVE" -C "$WORK_ROOT"
fi

cmake -S "$SOURCE_DIR" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DRDK_INSTALL_INTREE=ON \
  -DRDK_INSTALL_STATIC_LIBS=OFF \
  -DRDK_BUILD_PYTHON_WRAPPERS=OFF \
  -DRDK_BUILD_CPP_TESTS=OFF \
  -DRDK_BUILD_SWIG_WRAPPERS=OFF \
  -DRDK_BUILD_INCHI_SUPPORT=OFF \
  -DRDK_INSTALL_COMIC_FONTS=OFF \
  -DRDK_BUILD_CAIRO_SUPPORT=OFF \
  -DRDK_BUILD_DESCRIPTORS3D=ON \
  -DRDK_BUILD_COORDGEN_SUPPORT=ON \
  -DRDK_BUILD_MAEPARSER_SUPPORT=ON \
  -DRDK_BUILD_CHEMDRAW_SUPPORT=OFF \
  -DRDK_BUILD_PUBCHEMSHAPE_SUPPORT=OFF \
  -DRDK_USE_UNITY_BUILDS=OFF \
  -DBOOST_ROOT="$BOOST_ROOT" \
  -DBoost_DIR="$BOOST_ROOT/lib/cmake/Boost-${BOOST_VERSION}" \
  -DBoost_NO_SYSTEM_PATHS=ON

cmake --build "$BUILD_DIR" --parallel "$PARALLELISM" \
  --target libRDKitMolDraw2D.so libRDKitChemReactions.so

if [[ ! -d "$BUILD_DIR/lib" ]]; then
  echo "RDKit build did not produce build/lib" >&2
  exit 1
fi

rm -rf "$PACKAGE_ROOT"
mkdir -p "$PACKAGE_ROOT/$ROOT_NAME/build"
cp -a "$SOURCE_DIR/Code" "$PACKAGE_ROOT/$ROOT_NAME/"
cp -a "$BUILD_DIR/lib" "$PACKAGE_ROOT/$ROOT_NAME/build/"

for library in serialization iostreams wserialization; do
  for file in "$BOOST_ROOT"/lib/libboost_${library}.so*; do
    [[ -e "$file" || -L "$file" ]] || continue
    cp -a "$file" "$PACKAGE_ROOT/$ROOT_NAME/build/lib/"
  done
done

# Make the archive relocatable. The Docker runtime places all packaged shared
# libraries in one directory, so $ORIGIN is sufficient for RDKit and Boost.
while IFS= read -r -d '' library_file; do
  patchelf --set-rpath '$ORIGIN' "$library_file"
done < <(find "$PACKAGE_ROOT/$ROOT_NAME/build/lib" -maxdepth 1 -type f -name '*.so*' -print0)

ASSET="$DIST_DIR/rdkit_${VERSION_UNDERSCORE}_ubuntu_22_04_amd64.tar.gz"
rm -f "$ASSET"
tar --sort=name --owner=0 --group=0 --numeric-owner \
  -czf "$ASSET" -C "$PACKAGE_ROOT" "$ROOT_NAME/Code" "$ROOT_NAME/build/lib"

printf 'RDKit version: %s\nUpstream ref: %s\nBoost version: %s\nArtifact: %s\n' \
  "$VERSION" "$UPSTREAM_REF" "$BOOST_VERSION" "$(basename "$ASSET")" \
  > "$DIST_DIR/rdkit_${VERSION_UNDERSCORE}_manifest.txt"
(
  cd "$(dirname "$ASSET")"
  sha256sum "$(basename "$ASSET")"
) | tee "$DIST_DIR/rdkit_${VERSION_UNDERSCORE}_sha256.txt"

echo "Created $ASSET"
