#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成本地可打开的 NVHApp.xcodeproj/project.pbxproj。
所有 Swift 源码来自 ../Sources/NVHCore 与 ./NVHApp.swift。
运行： python3 generate_project.py
"""
from pathlib import Path
import uuid

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
CORE = ROOT / "Sources" / "NVHCore"

# 收集所有 swift 文件（App 入口 + 算法层 + UI 层）
app_entry = [HERE / "NVHApp.swift"]
core_files = sorted(CORE.glob("*.swift"))
all_swift = app_entry + core_files

# 固定 UUID（24 位十六进制），用稳定哈希保证多次生成一致
used = set()
def uid(key):
    import hashlib
    h = hashlib.md5(key.encode()).hexdigest()[:24].upper()
    while h in used:
        h = hashlib.md5((h + key).encode()).hexdigest()[:24].upper()
    used.add(h)
    return h

PROJECT = uid("PROJECT")
MAIN_GROUP = uid("MAIN_GROUP")
CORE_GROUP = uid("CORE_GROUP")
APP_GROUP = uid("APP_GROUP")
PRODUCTS_GROUP = uid("PRODUCTS_GROUP")
APP_TARGET = uid("APP_TARGET")
PRODUCT_REF = uid("PRODUCT_REF")
APP_PHASE_SOURCES = uid("APP_PHASE_SOURCES")
APP_PHASE_FRAMEWORKS = uid("APP_PHASE_FRAMEWORKS")
APP_PHASE_RESOURCES = uid("APP_PHASE_RESOURCES")
PROJ_CONFIG_LIST = uid("PROJ_CONFIG_LIST")
TARGET_CONFIG_LIST = uid("TARGET_CONFIG_LIST")
PROJ_DEBUG = uid("PROJ_DEBUG")
PROJ_RELEASE = uid("PROJ_RELEASE")
TGT_DEBUG = uid("TGT_DEBUG")
TGT_RELEASE = uid("TGT_RELEASE")
INFO_PLIST_REF = uid("INFO_PLIST")

file_refs = {}
build_files = {}
for f in all_swift:
    key = str(f.relative_to(ROOT))
    file_refs[f] = uid("ref:" + key)
    build_files[f] = uid("bf:" + key)

def file_ref_lines():
    out = []
    for f, ref in file_refs.items():
        name = f.name
        if f in app_entry:
            # 该文件位于 APP_GROUP（其 group path 已是 NVHApp），故这里只写文件名
            path = name
            group = APP_GROUP
        else:
            path = "../Sources/NVHCore/" + name
            group = CORE_GROUP
        out.append(f'\t\t{ref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = {name}; path = {path}; sourceTree = "<group>"; }};')
    return "\n".join(out)

def group_children(group):
    files = [f for f in all_swift if (f in app_entry) == (group == APP_GROUP)]
    return "\n".join(f"\t\t\t\t{file_refs[f]} /* {f.name} */," for f in files)

def build_file_lines():
    out = []
    for f in all_swift:
        out.append(f'\t\t{build_files[f]} /* {f.name} in Sources */ = {{isa = PBXBuildFile; fileRef = {file_refs[f]} /* {f.name} */; }};')
    return "\n".join(out)

def sources_phase():
    return "\n".join(f"\t\t\t\t{build_files[f]} /* {f.name} in Sources */," for f in all_swift)

content = f'''// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 56;
	objects = {{

/* Begin PBXBuildFile section */
{build_file_lines()}
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
{file_ref_lines()}
		{PRODUCT_REF} /* NVHApp.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = NVHApp.app; sourceTree = BUILT_PRODUCTS_DIR; }};
		{INFO_PLIST_REF} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		{APP_PHASE_FRAMEWORKS} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		{MAIN_GROUP} = {{
			isa = PBXGroup;
			children = (
				{APP_GROUP} /* NVHApp */,
				{CORE_GROUP} /* NVHCore */,
				{PRODUCTS_GROUP} /* Products */,
			);
			sourceTree = "<group>";
		}};
		{PRODUCTS_GROUP} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{PRODUCT_REF} /* NVHApp.app */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
		{APP_GROUP} /* NVHApp */ = {{
			isa = PBXGroup;
			children = (
				{file_refs[app_entry[0]]} /* NVHApp.swift */,
				{INFO_PLIST_REF} /* Info.plist */,
			);
			path = NVHApp;
			sourceTree = "<group>";
		}};
		{CORE_GROUP} /* NVHCore */ = {{
			isa = PBXGroup;
			children = (
{group_children(CORE_GROUP)}
			);
			path = ../Sources/NVHCore;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{APP_TARGET} /* NVHApp */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {TARGET_CONFIG_LIST} /* Build configuration list for PBXNativeTarget "NVHApp" */;
			buildPhases = (
				{APP_PHASE_SOURCES} /* Sources */,
				{APP_PHASE_FRAMEWORKS} /* Frameworks */,
				{APP_PHASE_RESOURCES} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = NVHApp;
			productName = NVHApp;
			productReference = {PRODUCT_REF} /* NVHApp.app */;
			productType = "com.apple.product-type.application";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{PROJECT} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1500;
				LastUpgradeCheck = 1500;
				TargetAttributes = {{
					{APP_TARGET} = {{
						CreatedOnToolsVersion = 15.0;
					}};
				}};
			}};
			buildConfigurationList = {PROJ_CONFIG_LIST} /* Build configuration list for PBXProject "NVHApp" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
			);
			mainGroup = {MAIN_GROUP};
			productRefGroup = {PRODUCTS_GROUP} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{APP_TARGET} /* NVHApp */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{APP_PHASE_RESOURCES} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		{APP_PHASE_SOURCES} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{sources_phase()}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
		{PROJ_DEBUG} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				GCC_C_LANGUAGE_STANDARD = gnu17;
				GCC_DYNAMIC_NO_PIC = NO;
				GCC_NO_COMMON_BLOCKS = YES;
				GCC_OPTIMIZATION_LEVEL = 0;
				GCC_PREPROCESSOR_DEFINITIONS = (
					"DEBUG=1",
					"$(inherited)",
				);
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = iphoneos;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
			}};
			name = Debug;
		}};
		{PROJ_RELEASE} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				ENABLE_NS_ASSERTIONS = NO;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				GCC_C_LANGUAGE_STANDARD = gnu17;
				GCC_NO_COMMON_BLOCKS = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				MTL_ENABLE_DEBUG_INFO = NO;
				SDKROOT = iphoneos;
				SWIFT_COMPILATION_MODE = wholemodule;
				VALIDATE_PRODUCT = YES;
			}};
			name = Release;
		}};
		{TGT_DEBUG} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_STYLE = Manual;
				CODE_SIGNING_ALLOWED = NO;
				CURRENT_PROJECT_VERSION = 1;
				GENERATE_INFOPLIST_FILE = YES;
				INFOPLIST_FILE = NVHApp/Info.plist;
				INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;
				INFOPLIST_KEY_UILaunchScreen_Generation = YES;
				INFOPLIST_KEY_UISupportedInterfaceOrientations = "UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 1.0;
				PRODUCT_BUNDLE_IDENTIFIER = com.example.nvhanalysis.ios;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Debug;
		}};
		{TGT_RELEASE} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_STYLE = Manual;
				CODE_SIGNING_ALLOWED = NO;
				CURRENT_PROJECT_VERSION = 1;
				GENERATE_INFOPLIST_FILE = YES;
				INFOPLIST_FILE = NVHApp/Info.plist;
				INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES;
				INFOPLIST_KEY_UILaunchScreen_Generation = YES;
				INFOPLIST_KEY_UISupportedInterfaceOrientations = "UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 1.0;
				PRODUCT_BUNDLE_IDENTIFIER = com.example.nvhanalysis.ios;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Release;
		}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{PROJ_CONFIG_LIST} /* Build configuration list for PBXProject "NVHApp" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{PROJ_DEBUG} /* Debug */,
				{PROJ_RELEASE} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{TARGET_CONFIG_LIST} /* Build configuration list for PBXNativeTarget "NVHApp" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{TGT_DEBUG} /* Debug */,
				{TGT_RELEASE} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */
	}};
	rootObject = {PROJECT} /* Project object */;
}}
'''

out = HERE / "NVHApp.xcodeproj"
out.mkdir(exist_ok=True)
(out / "project.pbxproj").write_text(content, encoding="utf-8")
print("generated:", out / "project.pbxproj")
print("swift files:", len(all_swift))
for f in all_swift:
    print("  -", f.relative_to(ROOT))
