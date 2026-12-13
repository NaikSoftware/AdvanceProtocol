#!/usr/bin/env bash
# Create (or refresh) the blank, Blueprint-only RiverProto project for UE 5.9.
#
#   Tools/ue/create_project.sh            write .uproject + Config/*.ini + .mcp.json (idempotent)
#   Tools/ue/create_project.sh --force    overwrite files that already exist (a .bak copy is kept)
#
# Nothing here builds or launches the engine. Writes only under $PROJ:
#   RiverProto.uproject, Config/DefaultEngine.ini, Config/DefaultGame.ini,
#   Config/DefaultEditor.ini, Config/DefaultEditorPerProjectUserSettings.ini, .mcp.json,
#   Content/{Maps,Imported,Textures,Materials,Landscape,FX}/
#
# Sources: plugin names from Engine/Plugins (5.9 tree) and spec/mcp.md section 2.2; ini sections and
# cvar names from RendererSettings.h, BaseEngine.ini, BaseLinuxEngine.ini, PythonScriptPluginSettings.h,
# ModelContextProtocolSettings.h (5.9 source).
set -euo pipefail

PROJ="${RIVER_PROTO_DIR:-/home/naik/Dev/UE/RiverProto}"
UE="${UE_ROOT:-/home/naik/Dev/UE/UnrealEngine-5.9}"
NAME="RiverProto"
MCP_PORT="${RIVER_MCP_PORT:-8011}"     # 8000 is held by godot_ai (spec/mcp.md 2.1)
FORCE=0
[[ "${1:-}" == "--force" ]] && FORCE=1

case "$PROJ" in
  /home/naik/Dev/AdvanceProtocol*) echo "refusing to write into the Godot repo: $PROJ" >&2; exit 1 ;;
esac

log() { printf '[create_project] %s\n' "$*"; }

# write_file <path>  (content on stdin). Existing files are kept unless --force.
write_file() {
  local path="$1" tmp
  tmp="$(mktemp)"
  cat >"$tmp"
  if [[ -f "$path" ]]; then
    if cmp -s "$tmp" "$path"; then
      log "unchanged  $path"; rm -f "$tmp"; return
    fi
    if [[ $FORCE -eq 0 ]]; then
      log "exists     $path (differs; re-run with --force to overwrite)"; rm -f "$tmp"; return
    fi
    cp -p "$path" "$path.bak"
    log "overwrite  $path (old copy: $path.bak)"
  else
    log "write      $path"
  fi
  mkdir -p "$(dirname "$path")"
  mv "$tmp" "$path"
}

# Plugins we rely on must exist in this engine tree; fail early with a clear message otherwise.
check_plugin() {
  local hit
  hit="$(find "$UE/Engine/Plugins" -name "$1.uplugin" -print -quit 2>/dev/null || true)"
  if [[ -z "$hit" ]]; then
    log "WARNING: plugin $1 not found under $UE/Engine/Plugins"
  fi
}
if [[ -d "$UE/Engine/Plugins" ]]; then
  for p in Water WaterExtras Landmass PCG Niagara Interchange InterchangeEditor InterchangeAssets \
           PythonScriptPlugin EditorScriptingUtilities ModelContextProtocol ToolsetRegistry EditorToolset \
           SceneCaptureToolset PCGToolset NiagaraToolsets PerfToolset MovieRenderPipelineToolset \
           MovieRenderPipeline AllToolsets; do
    check_plugin "$p"
  done
else
  log "WARNING: engine not found at $UE (set UE_ROOT); plugin check skipped"
fi

mkdir -p "$PROJ/Config"
for d in Maps Imported Textures Materials Landscape FX; do mkdir -p "$PROJ/Content/$d"; done

# ---------------------------------------------------------------------------------- .uproject
# Blueprint-only (no "Modules"). EngineAssociation empty: a source build is picked by the
# launcher-less path given on the command line.
write_file "$PROJ/$NAME.uproject" <<'EOF'
{
	"FileVersion": 3,
	"EngineAssociation": "",
	"Category": "",
	"Description": "River map visual prototype (desktop ceiling for AdvanceProtocol's River board)",
	"Plugins": [
		{ "Name": "Water", "Enabled": true },
		{ "Name": "WaterExtras", "Enabled": true },
		{ "Name": "Landmass", "Enabled": true },
		{ "Name": "PCG", "Enabled": true },
		{ "Name": "Niagara", "Enabled": true },
		{ "Name": "Interchange", "Enabled": true },
		{ "Name": "InterchangeEditor", "Enabled": true },
		{ "Name": "InterchangeAssets", "Enabled": true },
		{ "Name": "MovieRenderPipeline", "Enabled": true },
		{ "Name": "PythonScriptPlugin", "Enabled": true },
		{ "Name": "EditorScriptingUtilities", "Enabled": true },
		{ "Name": "ModelContextProtocol", "Enabled": true },
		{ "Name": "ToolsetRegistry", "Enabled": true },
		{ "Name": "EditorToolset", "Enabled": true },
		{ "Name": "SceneCaptureToolset", "Enabled": true },
		{ "Name": "PCGToolset", "Enabled": true },
		{ "Name": "NiagaraToolsets", "Enabled": true },
		{ "Name": "PerfToolset", "Enabled": true },
		{ "Name": "MovieRenderPipelineToolset", "Enabled": true },
		{ "Name": "AllToolsets", "Enabled": false }
	]
}
EOF

# ---------------------------------------------------------------------------------- DefaultEngine.ini
write_file "$PROJ/Config/DefaultEngine.ini" <<'EOF'
[/Script/EngineSettings.GameMapsSettings]
EditorStartupMap=/Game/Maps/River.River
GameDefaultMap=/Game/Maps/River.River

[/Script/Engine.RendererSettings]
; Lumen GI and reflections (1 = Lumen for both cvars).
r.DynamicGlobalIlluminationMethod=1
r.ReflectionMethod=1
; Hardware ray tracing: Vulkan RT is experimental on Linux. If the RHI or GPU lacks it, Lumen falls
; back to software tracing on its own, which needs mesh distance fields, so keep those on.
r.RayTracing=True
r.Lumen.HardwareRayTracing=True
; 0 = surface cache, 1 = hit lighting, 2 = hit lighting for reflections only.
r.Lumen.HardwareRayTracing.LightingMode=2
r.Lumen.TraceMeshSDFs=1
r.GenerateMeshDistanceFields=True
r.SkinCache.CompileShaders=True
; Shadows: virtual shadow maps.
r.Shadow.Virtual.Enable=1
; Nanite and virtual texturing.
r.Nanite.ProjectEnabled=True
r.VirtualTextures=True
; Imported CC0 textures stay regular textures (import_assets.py sets VT streaming off explicitly).
r.VT.EnableAutoImport=False
; Manual exposure lives in the post-process volume; keep the project default off so nothing pumps.
r.DefaultFeature.AutoExposure=False
r.DefaultFeature.MotionBlur=False
r.DefaultFeature.LensFlare=False
; TSR.
r.AntiAliasingMethod=4
r.SupportSkyAtmosphere=True
r.SupportSkyAtmosphereAffectsHeightFog=True
r.CustomDepth=3
r.PathTracing=False
; Nothing is baked (Lumen only): no static lighting, no "lighting needs rebuild" overlay in captures.
r.AllowStaticLighting=False

[/Script/LinuxTargetPlatform.LinuxTargetSettings]
; SM6 only: required for Nanite/VSM/Lumen HW RT; BaseEngine.ini targets SM5 too.
-TargetedRHIs=SF_VULKAN_SM5
+TargetedRHIs=SF_VULKAN_SM6
RayTracingMode=Full

[ShaderPlatformConfig VULKAN_SM6]
; Bindless is necessary for Vulkan ray tracing (same line as BaseLinuxEngine.ini; repeated so the
; project still has it if the platform ini changes).
BindlessConfiguration=All

[/Script/PythonScriptPlugin.PythonScriptPluginSettings]
bRemoteExecution=True
RemoteExecutionMulticastGroupEndpoint=239.0.0.1:6766
RemoteExecutionMulticastBindAddress=127.0.0.1
bDeveloperMode=True


[/Script/Engine.Engine]
; Comparison captures are 1600x900 offscreen; no frame cap in the editor.
bSmoothFrameRate=False

[/Script/HardwareTargeting.HardwareTargetingSettings]
TargetedHardwareClass=Desktop
AppliedTargetedHardwareClass=Desktop
DefaultGraphicsPerformance=Maximum
AppliedDefaultGraphicsPerformance=Maximum
EOF

write_file "$PROJ/Config/DefaultGame.ini" <<'EOF'
[/Script/EngineSettings.GeneralProjectSettings]
ProjectName=RiverProto
Description=River map visual prototype
EOF

write_file "$PROJ/Config/DefaultEditorSettings.ini" <<'EOF'
[/Script/UnrealEd.EditorPerformanceSettings]
; Keep rendering at full speed while the editor window is not focused (remote/MCP-driven sessions).
bThrottleCPUWhenNotForeground=False
EOF

# ---------------------------------------------------------------------------------- MCP
# UModelContextProtocolSettings is config=EditorPerProjectUserSettings. ConfigHierarchy.h (5.9) has a
# "ProjectDefault" layer {PROJECT}/Config/Default{TYPE}.ini, so this file is read; a value saved later
# from Editor Preferences into Saved/Config/<Platform>Editor/EditorPerProjectUserSettings.ini wins
# over it. -ModelContextProtocolPort=<port> on the command line is the fallback.
write_file "$PROJ/Config/DefaultEditorPerProjectUserSettings.ini" <<EOF
[/Script/ModelContextProtocol.ModelContextProtocolSettings]
ServerPortNumber=$MCP_PORT
bAutoStartServer=True
ServerUrlPath=/mcp
bDumpMediaToDisk=True
EOF

write_file "$PROJ/.mcp.json" <<EOF
{ "mcpServers": { "unreal-mcp": { "type": "http", "url": "http://127.0.0.1:$MCP_PORT/mcp" } } }
EOF

cat <<EOF

[create_project] done. Next (nothing below has been run by this script):
  1. First launch (shader compile, plugin load):
       $UE/Engine/Binaries/Linux/UnrealEditor $PROJ/$NAME.uproject -ModelContextProtocolPort=$MCP_PORT
     The startup map /Game/Maps/River does not exist yet; the editor opens an empty level.
  2. Scripts, each in a full editor (-ExecutePythonScript=<abs path>; RIVER_QUIT=1 to exit after):
       Tools/ue/import_assets.py -> Tools/ue/materials.py -> Tools/ue/build_level.py -> Tools/ue/capture.py
EOF
