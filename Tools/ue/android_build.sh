#!/usr/bin/env bash
# Build, cook and package the phone APK of /Game/Maps/River_Phone (make it first with phone_map.py).
# Android settings live in Config/Android/*.ini only, so the desktop editor never sees them.
#
#   Tools/ue/android_build.sh            # build + cook + package + archive
#   ANDROID_JOBS=3 SHADER_FREE_PCT=75 Tools/ue/android_build.sh
#
# The machine has 32 GB and the editor often holds 12+ GB: compile jobs and shader workers are
# capped, and everything runs under choom so the OOM killer takes this build before the editor.
# -unrealexe: UAT otherwise looks for a RiverProtoEditor.target receipt that a content-only project never has.
# The cooker picks Android shader formats from the EDITOR engine ini (GEngineIni), not Config/Android:
# bBuildForES31=False is repeated on the cooker command line, or it cooks GLSL ES too.
set -euo pipefail
UE=/home/naik/Dev/UE/UnrealEngine-5.9
PROJ=/home/naik/Dev/UE/RiverProto/RiverProto.uproject
OUT=${ANDROID_ARCHIVE:-/home/naik/Dev/UE/Build/Android}
export ANDROID_HOME=${ANDROID_HOME:-/home/naik/Dev/android-sdk}
export ANDROID_SDK_ROOT=$ANDROID_HOME
export NDKROOT=${NDKROOT:-$ANDROID_HOME/ndk/28.2.13676358}
export NDK_ROOT=$NDKROOT
export JAVA_HOME=${JAVA_HOME:-/home/naik/Dev/jdk-21}
export PATH=$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH

# On-screen FPS + frame-time readout, and CSV frame stats (Saved/Profiling/CSV on the device)
# in 1200-frame files so logcat-free numbers can be pulled with adb.

# DisableAllScreenMessages: development builds draw engine warnings over the picture (s59: the planar
# reflection's "needs the global clip plane"); none may show on the owner's phone or in a capture.
CMDLINE='-ExecCmds="stat fps,stat unit,DisableAllScreenMessages" -csvCaptureFrames=1200 -csvRepeat=50 -csvGpuStats'
# PHONE_CLIP_PLANE=1: r.AllowGlobalClipPlane, which clips a PlanarReflection at its plane. The shader
# compiler reads the cooker's own value of that cvar, not the Android ini's, so it goes to the cook
# and to the device's command line both (DefaultEngine.ini is not committed).
CLIP=""
if [ "${PHONE_CLIP_PLANE:-0}" = 1 ]; then
  CLIP=" -ini:Engine:[/Script/Engine.RendererSettings]:r.AllowGlobalClipPlane=True"
  CMDLINE="$CMDLINE$CLIP"
fi
exec choom -n 900 -- "$UE/Engine/Build/BatchFiles/RunUAT.sh" BuildCookRun \
  -project="$PROJ" -platform=Android -cookflavor=ASTC -clientconfig=Development \
  -build -nocompileeditor -cook -map=/Game/Maps/River_Phone -stage -pak -package \
  -archive -archivedirectory="$OUT" -noP4 -utf8output \
  -cmdline="$CMDLINE" \
  -unrealexe="$UE/Engine/Binaries/Linux/UnrealEditor-Cmd" \
  -ubtargs="-MaxParallelActions=${ANDROID_JOBS:-3}" \
  -additionalcookeroptions="-ini:Engine:[DevOptions.Shaders]:PercentageUnusedShaderCompilingThreads=${SHADER_FREE_PCT:-75} -ModelContextProtocolPort=18099 -ini:Engine:[/Script/AndroidRuntimeSettings.AndroidRuntimeSettings]:bBuildForES31=False -ini:Engine:[/Script/PythonScriptPlugin.PythonScriptPluginSettings]:bRemoteExecution=False$CLIP"
