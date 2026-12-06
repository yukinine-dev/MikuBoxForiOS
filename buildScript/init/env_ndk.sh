#!/bin/bash

if [ -z "${ANDROID_HOME:-}" ]; then
  if [ -d "$HOME/Android/Sdk" ]; then
    export ANDROID_HOME="$HOME/Android/Sdk"
  elif [ -d "$HOME/.local/lib/android/sdk" ]; then
    export ANDROID_HOME="$HOME/.local/lib/android/sdk"
  elif [ -d "$HOME/Library/Android/sdk" ]; then
    export ANDROID_HOME="$HOME/Library/Android/sdk"
  fi
fi

_NDK=""
# Prefer NDK r29 / r28 / r30 first: cronet-go's prebuilt libcronet.a emits newer
# AArch64 LLVM relocations (e.g. R_AARCH64_GOTPCREL32 / 315), whereas GitHub
# Actions runners pre-export ANDROID_NDK_HOME pointing at NDK r27 whose ld.lld
# rejects relocation 315.
if [ -n "${ANDROID_HOME:-}" ]; then
  for _pattern in "29.*" "28.*" "30.*"; do
    for _candidate in $({ ls -d "$ANDROID_HOME"/ndk/$_pattern/ 2>/dev/null || true; } | sort -Vr); do
      if [ -f "${_candidate%/}/source.properties" ]; then
        _NDK="${_candidate%/}"
        break 2
      fi
    done
  done
fi

[ -f "$_NDK/source.properties" ] || _NDK="${ANDROID_NDK_HOME:-}"
_NDK="${_NDK%/}"
[ -f "$_NDK/source.properties" ] || _NDK="${NDK:-}"
_NDK="${_NDK%/}"
[ -f "$_NDK/source.properties" ] || _NDK="${ANDROID_HOME:-}/ndk-bundle"
# Fallback: newest installed NDK that is actually complete (partial downloads
# have no source.properties).
if [ ! -f "$_NDK/source.properties" ] && [ -n "${ANDROID_HOME:-}" ]; then
  for _candidate in $({ ls -d "$ANDROID_HOME"/ndk/*/ 2>/dev/null || true; } | sort -Vr); do
    if [ -f "${_candidate%/}/source.properties" ]; then
      _NDK="${_candidate%/}"
      break
    fi
  done
fi

if [ ! -f "$_NDK/source.properties" ]; then
  echo "Error: NDK not found."
  exit 1
fi

echo "Using Android NDK: $_NDK"
export ANDROID_NDK_HOME="$_NDK"
export NDK="$_NDK"
