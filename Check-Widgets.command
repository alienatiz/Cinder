#!/bin/bash
# Link an isolated WidgetKit fixture, without loading a widget or accessing a container.
set -euo pipefail
cd "$(dirname "$0")"
source ./Build-Identity.sh
source ./Check-Toolchain.sh
source ./Tools/WidgetBuild.sh
cinder_check_toolchain
cinder_compile_widget "$PWD/.build/widget-sdk/WidgetSDKProbe" 6 Tools/Probes/WidgetKit.swift
echo "WidgetKit probe linked for $TARGET_ARCH, macOS $MINIMUM_MACOS. Registration and data sharing were not tested."
