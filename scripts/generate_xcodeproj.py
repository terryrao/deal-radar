#!/usr/bin/env python3
"""Deterministic Xcode project generator for Deal Radar.

Produces DealRadar.xcodeproj/project.pbxproj and a shared DealRadar.xcscheme
with SHA-256 derived 24-hex object IDs so repeated runs are byte-for-byte identical.
Uses Python 3 standard library only.
"""

from __future__ import annotations

import hashlib
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
APP_DIR = REPO_ROOT / "DealRadar"
SOURCES_DIR = APP_DIR / "Sources"
RESOURCES_DIR = APP_DIR / "Resources"
PBXPROJ_PATH = REPO_ROOT / "DealRadar.xcodeproj" / "project.pbxproj"
SCHEME_PATH = (
    REPO_ROOT
    / "DealRadar.xcodeproj"
    / "xcshareddata"
    / "xcschemes"
    / "DealRadar.xcscheme"
)

BUNDLE_ID = "com.terryrao.dealradar"
APP_NAME = "DealRadar"
IOS_DEPLOYMENT_TARGET = "17.0"
MACOS_DEPLOYMENT_TARGET = "14.0"


def oid(key: str) -> str:
    return hashlib.sha256(key.encode("utf-8")).hexdigest()[:24].upper()


def rel_posix(path: Path) -> str:
    return path.relative_to(REPO_ROOT).as_posix()


def generate_pbxproj() -> str:
    swift_files = sorted(SOURCES_DIR.rglob("*.swift"))
    if not swift_files:
        raise RuntimeError(f"No Swift files found under {SOURCES_DIR}")

    bundled_catalog = RESOURCES_DIR / "BundledCatalog.json"
    assets_dir = RESOURCES_DIR / "Assets.xcassets"
    info_plist = APP_DIR / "Info.plist"

    for required in (bundled_catalog, assets_dir, info_plist):
        if not required.exists():
            raise RuntimeError(f"Missing required resource: {required}")

    # Core deterministic IDs
    project_id = oid("project:DealRadar")
    main_group_id = oid("group:root")
    products_group_id = oid("group:Products")
    app_product_ref_id = oid("fileref:DealRadar.app")
    app_target_id = oid("target:DealRadar")
    sources_phase_id = oid("phase:Sources")
    frameworks_phase_id = oid("phase:Frameworks")
    resources_phase_id = oid("phase:Resources")
    pkg_ref_id = oid("pkgref:Packages/DealRadarCore")
    pkg_dep_id = oid("pkgdep:DealRadarCore")
    pkg_build_file_id = oid("buildfile:DealRadarCore")

    proj_cfg_list_id = oid("cfglist:project")
    proj_debug_id = oid("cfg:project:Debug")
    proj_release_id = oid("cfg:project:Release")
    tgt_cfg_list_id = oid("cfglist:target:DealRadar")
    tgt_debug_id = oid("cfg:target:Debug")
    tgt_release_id = oid("cfg:target:Release")

    build_file_lines: list[str] = []
    file_ref_lines: list[str] = []
    source_build_ids: list[str] = []
    resource_build_ids: list[str] = []

    # Local Swift package product build file
    build_file_lines.append(
        f'\t\t{pkg_build_file_id} /* DealRadarCore in Frameworks */ = {{isa = PBXBuildFile; productRef = {pkg_dep_id} /* DealRadarCore */; }};'
    )

    # Info.plist (referenced for inspection only, NOT in PBXResourcesBuildPhase)
    info_plist_ref_id = oid("fileref:DealRadar/Info.plist")
    file_ref_lines.append(
        f'\t\t{info_plist_ref_id} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};'
    )

    # Resources (BundledCatalog.json + Assets.xcassets)
    res_catalog_ref = oid("fileref:DealRadar/Resources/BundledCatalog.json")
    res_catalog_bf = oid("buildfile:DealRadar/Resources/BundledCatalog.json")
    file_ref_lines.append(
        f'\t\t{res_catalog_ref} /* BundledCatalog.json */ = {{isa = PBXFileReference; lastKnownFileType = text.json; path = BundledCatalog.json; sourceTree = "<group>"; }};'
    )
    build_file_lines.append(
        f'\t\t{res_catalog_bf} /* BundledCatalog.json in Resources */ = {{isa = PBXBuildFile; fileRef = {res_catalog_ref} /* BundledCatalog.json */; }};'
    )
    resource_build_ids.append(f"\t\t\t\t{res_catalog_bf} /* BundledCatalog.json in Resources */,")

    res_assets_ref = oid("fileref:DealRadar/Resources/Assets.xcassets")
    res_assets_bf = oid("buildfile:DealRadar/Resources/Assets.xcassets")
    file_ref_lines.append(
        f'\t\t{res_assets_ref} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>"; }};'
    )
    build_file_lines.append(
        f'\t\t{res_assets_bf} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {res_assets_ref} /* Assets.xcassets */; }};'
    )
    resource_build_ids.append(f"\t\t\t\t{res_assets_bf} /* Assets.xcassets in Resources */,")

    # App product file reference
    file_ref_lines.append(
        f'\t\t{app_product_ref_id} /* {APP_NAME}.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {APP_NAME}.app; sourceTree = BUILT_PRODUCTS_DIR; }};'
    )

    # Swift source files organized under flat path relative to repo root inside group hierarchy
    group_children: dict[Path, list[tuple[str, str]]] = {}

    def ensure_dir_chain(directory: Path) -> None:
        current = directory
        while current != REPO_ROOT:
            group_children.setdefault(current, [])
            parent = current.parent
            entry = (oid(f"group:{rel_posix(current)}"), current.name)
            group_children.setdefault(parent, [])
            if entry not in group_children[parent]:
                group_children[parent].append(entry)
            current = parent

    ensure_dir_chain(APP_DIR)
    ensure_dir_chain(RESOURCES_DIR)
    ensure_dir_chain(SOURCES_DIR)
    group_children[APP_DIR].append((info_plist_ref_id, "Info.plist"))
    group_children[RESOURCES_DIR].append((res_assets_ref, "Assets.xcassets"))
    group_children[RESOURCES_DIR].append((res_catalog_ref, "BundledCatalog.json"))

    for swift_path in swift_files:
        rp = rel_posix(swift_path)
        fr_id = oid(f"fileref:{rp}")
        bf_id = oid(f"buildfile:{rp}")
        ensure_dir_chain(swift_path.parent)
        file_ref_lines.append(
            f'\t\t{fr_id} /* {swift_path.name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {swift_path.name}; sourceTree = "<group>"; }};'
        )
        build_file_lines.append(
            f'\t\t{bf_id} /* {swift_path.name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fr_id} /* {swift_path.name} */; }};'
        )
        source_build_ids.append(f"\t\t\t\t{bf_id} /* {swift_path.name} in Sources */,")
        group_children[swift_path.parent].append((fr_id, swift_path.name))

    group_lines: list[str] = []
    # Main group
    main_children = [
        f"\t\t\t\t{oid('group:DealRadar')} /* DealRadar */,",
        f"\t\t\t\t{products_group_id} /* Products */,",
    ]
    group_lines.append(
        f"""\t\t{main_group_id} = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
{chr(10).join(main_children)}
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )
    group_lines.append(
        f"""\t\t{products_group_id} /* Products */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{app_product_ref_id} /* {APP_NAME}.app */,
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )

    for directory in sorted(group_children.keys(), key=lambda p: p.as_posix()):
        if directory == REPO_ROOT:
            continue
        gid = oid(f"group:{rel_posix(directory)}")
        children_sorted = sorted(group_children[directory], key=lambda item: item[1])
        children_text = "\n".join(
            f"\t\t\t\t{cid} /* {cname} */," for cid, cname in children_sorted
        )
        group_lines.append(
            f"""\t\t{gid} /* {directory.name} */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
{children_text}
\t\t\t);
\t\t\tpath = {directory.name};
\t\t\tsourceTree = "<group>";
\t\t}};"""
        )

    pbx = f"""// !$*UTF8*$!
{{
\tarchiveVersion = 1;
\tclasses = {{
\t}};
\tobjectVersion = 56;
\tobjects = {{

/* Begin PBXBuildFile section */
{chr(10).join(sorted(build_file_lines))}
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
{chr(10).join(sorted(file_ref_lines))}
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
\t\t{frameworks_phase_id} /* Frameworks */ = {{
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\t{pkg_build_file_id} /* DealRadarCore in Frameworks */,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
{chr(10).join(group_lines)}
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
\t\t{app_target_id} /* {APP_NAME} */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {tgt_cfg_list_id} /* Build configuration list for PBXNativeTarget "{APP_NAME}" */;
\t\t\tbuildPhases = (
\t\t\t\t{sources_phase_id} /* Sources */,
\t\t\t\t{frameworks_phase_id} /* Frameworks */,
\t\t\t\t{resources_phase_id} /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tname = {APP_NAME};
\t\t\tpackageProductDependencies = (
\t\t\t\t{pkg_dep_id} /* DealRadarCore */,
\t\t\t);
\t\t\tproductName = {APP_NAME};
\t\t\tproductReference = {app_product_ref_id} /* {APP_NAME}.app */;
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
\t\t{project_id} /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastSwiftUpdateCheck = 1600;
\t\t\t\tLastUpgradeCheck = 1600;
\t\t\t\tTargetAttributes = {{
\t\t\t\t\t{app_target_id} = {{
\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;
\t\t\t\t\t}};
\t\t\t\t}};
\t\t\t}};
\t\t\tbuildConfigurationList = {proj_cfg_list_id} /* Build configuration list for PBXProject "{APP_NAME}" */;
\t\t\tcompatibilityVersion = "Xcode 14.0";
\t\t\tdevelopmentRegion = zh_CN;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\tzh_CN,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = {main_group_id};
\t\t\tpackageReferences = (
\t\t\t\t{pkg_ref_id} /* XCLocalSwiftPackageReference "Packages/DealRadarCore" */,
\t\t\t);
\t\t\tproductRefGroup = {products_group_id} /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t{app_target_id} /* {APP_NAME} */,
\t\t\t);
\t\t}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
\t\t{resources_phase_id} /* Resources */ = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
{chr(10).join(resource_build_ids)}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
\t\t{sources_phase_id} /* Sources */ = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
{chr(10).join(source_build_ids)}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
\t\t{proj_debug_id} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;
\t\t\t\tCOPY_PHASE_STRIP = NO;
\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;
\t\t\t\tENABLE_STRICT_OBJC_MSGSEND = YES;
\t\t\t\tENABLE_TESTABILITY = YES;
\t\t\t\tGCC_DYNAMIC_NO_PIC = NO;
\t\t\t\tGCC_NO_COMMON_BLOCKS = YES;
\t\t\t\tGCC_OPTIMIZATION_LEVEL = 0;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = {IOS_DEPLOYMENT_TARGET};
\t\t\t\tMACOSX_DEPLOYMENT_TARGET = {MACOS_DEPLOYMENT_TARGET};
\t\t\t\tMTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
\t\t\t\tONLY_ACTIVE_ARCH = YES;
\t\t\t\tSDKROOT = auto;
\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t}};
\t\t\tname = Debug;
\t\t}};
\t\t{proj_release_id} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;
\t\t\t\tCOPY_PHASE_STRIP = NO;
\t\t\t\tDEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
\t\t\t\tENABLE_NS_ASSERTIONS = NO;
\t\t\t\tENABLE_STRICT_OBJC_MSGSEND = YES;
\t\t\t\tGCC_NO_COMMON_BLOCKS = YES;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = {IOS_DEPLOYMENT_TARGET};
\t\t\t\tMACOSX_DEPLOYMENT_TARGET = {MACOS_DEPLOYMENT_TARGET};
\t\t\t\tMTL_ENABLE_DEBUG_INFO = NO;
\t\t\t\tSDKROOT = auto;
\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-O";
\t\t\t\tVALIDATE_PRODUCT = YES;
\t\t\t}};
\t\t\tname = Release;
\t\t}};
\t\t{tgt_debug_id} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tENABLE_APP_SANDBOX = NO;
\t\t\t\tENABLE_PREVIEWS = YES;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = DealRadar/Info.plist;
\t\t\t\t"INFOPLIST_KEY_LSRequiresIPhoneOS[sdk=iphone*]" = YES;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0.0;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx";
\t\t\t\tSUPPORTS_MACCATALYST = NO;
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;
\t\t\t\tSWIFT_STRICT_CONCURRENCY = complete;
\t\t\t\tSWIFT_VERSION = 6.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t}};
\t\t\tname = Debug;
\t\t}};
\t\t{tgt_release_id} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tENABLE_APP_SANDBOX = NO;
\t\t\t\tENABLE_PREVIEWS = YES;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = DealRadar/Info.plist;
\t\t\t\t"INFOPLIST_KEY_LSRequiresIPhoneOS[sdk=iphone*]" = YES;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0.0;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx";
\t\t\t\tSUPPORTS_MACCATALYST = NO;
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;
\t\t\t\tSWIFT_STRICT_CONCURRENCY = complete;
\t\t\t\tSWIFT_VERSION = 6.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t}};
\t\t\tname = Release;
\t\t}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
\t\t{proj_cfg_list_id} /* Build configuration list for PBXProject "{APP_NAME}" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{proj_debug_id} /* Debug */,
\t\t\t\t{proj_release_id} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
\t\t{tgt_cfg_list_id} /* Build configuration list for PBXNativeTarget "{APP_NAME}" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{tgt_debug_id} /* Debug */,
\t\t\t\t{tgt_release_id} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
/* End XCConfigurationList section */

/* Begin XCLocalSwiftPackageReference section */
\t\t{pkg_ref_id} /* XCLocalSwiftPackageReference "Packages/DealRadarCore" */ = {{
\t\t\tisa = XCLocalSwiftPackageReference;
\t\t\trelativePath = Packages/DealRadarCore;
\t\t}};
/* End XCLocalSwiftPackageReference section */

/* Begin XCSwiftPackageProductDependency section */
\t\t{pkg_dep_id} /* DealRadarCore */ = {{
\t\t\tisa = XCSwiftPackageProductDependency;
\t\t\tpackage = {pkg_ref_id} /* XCLocalSwiftPackageReference "Packages/DealRadarCore" */;
\t\t\tproductName = DealRadarCore;
\t\t}};
/* End XCSwiftPackageProductDependency section */
\t}};
\trootObject = {project_id} /* Project object */;
}}
"""
    return pbx


def generate_scheme() -> str:
    app_target_id = oid("target:DealRadar")
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES"
      buildArchitectures = "Automatic">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{app_target_id}"
               BuildableName = "{APP_NAME}.app"
               BlueprintName = "{APP_NAME}"
               ReferencedContainer = "container:{APP_NAME}.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{app_target_id}"
            BuildableName = "{APP_NAME}.app"
            BlueprintName = "{APP_NAME}"
            ReferencedContainer = "container:{APP_NAME}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{app_target_id}"
            BuildableName = "{APP_NAME}.app"
            BlueprintName = "{APP_NAME}"
            ReferencedContainer = "container:{APP_NAME}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""


def main() -> None:
    PBXPROJ_PATH.parent.mkdir(parents=True, exist_ok=True)
    SCHEME_PATH.parent.mkdir(parents=True, exist_ok=True)
    PBXPROJ_PATH.write_text(generate_pbxproj(), encoding="utf-8")
    SCHEME_PATH.write_text(generate_scheme(), encoding="utf-8")
    print(f"Generated {PBXPROJ_PATH}")
    print(f"Generated {SCHEME_PATH}")


if __name__ == "__main__":
    main()
