#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
test_build_dir="$(mktemp -d /tmp/myfotocatalog-tests.XXXXXX)"

COMMON_DEV="MyFotoCatalog/AdjustmentSettings.swift MyFotoCatalog/LUTService.swift MyFotoCatalog/MaskModel.swift MyFotoCatalog/AIMaskService.swift MyFotoCatalog/RetouchService.swift MyFotoCatalog/DenoiseService.swift MyFotoCatalog/SmartEditService.swift MyFotoCatalog/AlterEgoService.swift MyFotoCatalog/MetadataService.swift MyFotoCatalog/RAWDecoderService.swift MyFotoCatalog/DCPProfile.swift MyFotoCatalog/AutoToneService.swift MyFotoCatalog/LensfunDatabase.swift MyFotoCatalog/PreviewInteractionService.swift MyFotoCatalog/CoreMLModelManager.swift MyFotoCatalog/Shaders/MetalKernelLibrary.swift MyFotoCatalog/ColorDevelopProcessor.swift MyFotoCatalog/HSLShader.swift MyFotoCatalog/FilterUtility.swift MyFotoCatalog/RenderPipeline.swift"

swiftc MyFotoCatalog/LibraryDatabase.swift tests/LibraryDatabaseTests.swift -o "$test_build_dir/library"
swiftc MyFotoCatalog/PhotoItem.swift MyFotoCatalog/LibraryDatabase.swift MyFotoCatalog/LibraryQuery.swift tests/LibraryQueryTests.swift -o "$test_build_dir/query"
swiftc $COMMON_DEV MyFotoCatalog/LibraryDatabase.swift MyFotoCatalog/CatalogStore.swift MyFotoCatalog/ImportService.swift tests/ImportServiceTests.swift -o "$test_build_dir/import"
swiftc MyFotoCatalog/PhotoItem.swift MyFotoCatalog/LibraryDatabase.swift MyFotoCatalog/MetadataService.swift MyFotoCatalog/LibraryScanService.swift MyFotoCatalog/LibraryQuery.swift tests/LibraryWorkflowTests.swift -o "$test_build_dir/workflow"
swiftc MyFotoCatalog/CullingSelection.swift tests/CullingSelectionTests.swift -o "$test_build_dir/selection"
swiftc MyFotoCatalog/ThumbnailService.swift tests/ThumbnailServiceTests.swift -o "$test_build_dir/thumbnail"
swiftc $COMMON_DEV MyFotoCatalog/CatalogStore.swift MyFotoCatalog/CullingPreviewService.swift tests/CullingPreviewTests.swift -o "$test_build_dir/culling-preview"
swiftc $COMMON_DEV MyFotoCatalog/PhotoItem.swift MyFotoCatalog/LibraryDatabase.swift MyFotoCatalog/LibraryQuery.swift MyFotoCatalog/AdjustmentPreset.swift MyFotoCatalog/KeyboardNavigation.swift tests/Phase2FeaturesTests.swift -o "$test_build_dir/phase2"
swiftc $COMMON_DEV MyFotoCatalog/CatalogStore.swift MyFotoCatalog/EditHistory.swift tests/Phase0Tests.swift -o "$test_build_dir/phase0"
swiftc $COMMON_DEV MyFotoCatalog/AISettingsStore.swift MyFotoCatalog/OpenAIClient.swift MyFotoCatalog/LiteRTGemmaService.swift tests/Phase8AITests.swift -o "$test_build_dir/phase8-ai"
swiftc $COMMON_DEV tests/Phase2AutoAndDevelopTests.swift -o "$test_build_dir/phase2-auto"
swiftc $COMMON_DEV tests/Phase1RAWAndDCPTests.swift -o "$test_build_dir/phase1-raw"
swiftc $COMMON_DEV MyFotoCatalog/ReferenceMatchService.swift tests/Phase3LooksAndLUTTests.swift -o "$test_build_dir/phase3-lut"
swiftc $COMMON_DEV tests/Phase4to7AdvancedTests.swift -o "$test_build_dir/phase4to7"
swiftc $COMMON_DEV MyFotoCatalog/ExportOptions.swift MyFotoCatalog/RenderService.swift MyFotoCatalog/ContactSheetPDFService.swift MyFotoCatalog/PhotoItem.swift MyFotoCatalog/LibraryDatabase.swift MyFotoCatalog/CatalogStore.swift MyFotoCatalog/ImportService.swift tests/Phase9to13ExtrasTests.swift -o "$test_build_dir/phase9to13"
swiftc $COMMON_DEV MyFotoCatalog/PhotoItem.swift MyFotoCatalog/LibraryDatabase.swift MyFotoCatalog/LibraryQuery.swift MyFotoCatalog/LibraryScanService.swift MyFotoCatalog/CatalogStore.swift MyFotoCatalog/AdjustmentPreset.swift MyFotoCatalog/ReferenceMatchService.swift MyFotoCatalog/ExportOptions.swift MyFotoCatalog/RenderService.swift MyFotoCatalog/MCP/MCPTypes.swift MyFotoCatalog/MCP/MCPToolRegistry.swift MyFotoCatalog/MCP/MCPPhotoEditEngine.swift MyFotoCatalog/MCP/MCPHTTPServer.swift tests/Phase15MCPServerTests.swift -o "$test_build_dir/phase15-mcp"

"$test_build_dir/phase0"
"$test_build_dir/library"
"$test_build_dir/query"
"$test_build_dir/import"
"$test_build_dir/workflow"
"$test_build_dir/selection"
"$test_build_dir/thumbnail"
"$test_build_dir/culling-preview"
"$test_build_dir/phase2"
"$test_build_dir/phase8-ai"
"$test_build_dir/phase2-auto"
"$test_build_dir/phase1-raw"
"$test_build_dir/phase3-lut"
"$test_build_dir/phase4to7"
"$test_build_dir/phase9to13"
"$test_build_dir/phase15-mcp"

if [[ "${1:-}" == "--performance" ]]; then
    swiftc MyFotoCatalog/PhotoItem.swift MyFotoCatalog/LibraryDatabase.swift MyFotoCatalog/MetadataService.swift MyFotoCatalog/LibraryScanService.swift tests/LibraryScanPerformanceTests.swift -o "$test_build_dir/scan"
    "$test_build_dir/scan"
fi

printf 'Test binaries: %s\n' "$test_build_dir"
