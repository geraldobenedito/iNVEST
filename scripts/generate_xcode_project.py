#!/usr/bin/env python3
"""Generate the native project deterministically; no XcodeGen dependency."""
from pathlib import Path
import argparse
import hashlib
import json

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--increment-build", action="store_true", help="Increment only the build, keeping version 2.3.")
args = parser.parse_args()
version_path = ROOT / "config/version.json"
version = json.loads(version_path.read_text())
if version.get("version") != "2.3" or type(version.get("build")) is not int or version["build"] < 0:
    raise SystemExit("config/version.json must contain version 2.3 and a nonnegative integer build.")
if args.increment_build:
    version["build"] += 1
    version_path.write_text(json.dumps(version, indent=2) + "\n")
project = ROOT / "iNVEST2.xcodeproj"
project.mkdir(exist_ok=True)


def ident(key):
    return hashlib.sha1(key.encode()).hexdigest()[:24].upper()


def quote(value):
    return json.dumps(str(value))


objects = []


def add(key, text):
    objects.append(f"{ident(key)} = {{ {text} }};")
    return ident(key)


def refs(keys):
    return "(" + ",".join(ident(k) for k in keys) + (",)" if keys else ")")


swift = sorted(p.relative_to(ROOT).as_posix() for p in (ROOT / "iNVEST2").rglob("*.swift"))
tests = sorted(p.relative_to(ROOT).as_posix() for p in (ROOT / "iNVEST2UITests").glob("*.swift"))
resources = ["iNVEST2/Resources/Assets.xcassets", "iNVEST2/Resources/PrivacyInfo.xcprivacy"]
storekit = "config/storekit/iNVEST.storekit"
for path in swift + tests + resources + [storekit]:
    kind = "sourcecode.swift" if path.endswith(".swift") else "folder.assetcatalog" if path.endswith(".xcassets") else "text.json" if path == storekit else "text.xml"
    add("file:" + path, f"isa = PBXFileReference; lastKnownFileType = {kind}; path = {quote(path)}; sourceTree = SOURCE_ROOT;")
    add("build:" + path, f"isa = PBXBuildFile; fileRef = {ident('file:' + path)};")
add("product", 'isa = PBXFileReference; explicitFileType = wrapper.application; path = iNVEST2.app; sourceTree = BUILT_PRODUCTS_DIR;')
add("testProduct", 'isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = iNVEST2UITests.xctest; sourceTree = BUILT_PRODUCTS_DIR;')
add("main", f"isa = PBXGroup; children = {refs(['appGroup', 'testsGroup', 'products'])}; sourceTree = \"<group>\";")
add("appGroup", f"isa = PBXGroup; name = \"iNVEST 2\"; children = {refs(['file:' + p for p in swift + resources])}; sourceTree = \"<group>\";")
add("testsGroup", f"isa = PBXGroup; name = UITests; children = {refs(['file:' + p for p in tests + [storekit]])}; sourceTree = \"<group>\";")
add("products", f"isa = PBXGroup; name = Products; children = {refs(['product','testProduct'])}; sourceTree = \"<group>\";")
for phase, files, isa in [("sources", swift, "PBXSourcesBuildPhase"), ("testSources", tests, "PBXSourcesBuildPhase"), ("resources", resources, "PBXResourcesBuildPhase"), ("testResources", [storekit], "PBXResourcesBuildPhase")]:
    add(phase, f"isa = {isa}; buildActionMask = 2147483647; files = {refs(['build:' + p for p in files]) if files else '()'}; runOnlyForDeploymentPostprocessing = 0;")
add("package", 'isa = XCLocalSwiftPackageReference; relativePath = Packages/InvestCore;')
add("packageProduct", f"isa = XCSwiftPackageProductDependency; package = {ident('package')}; productName = InvestCore;")
add("packageBuild", f"isa = PBXBuildFile; productRef = {ident('packageProduct')};")
add("frameworks", f"isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = {refs(['packageBuild'])}; runOnlyForDeploymentPostprocessing = 0;")
add("testFrameworks", "isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;")
add("appTarget", f"isa = PBXNativeTarget; buildConfigurationList = {ident('appConfigs')}; buildPhases = {refs(['sources','frameworks','resources'])}; buildRules = (); dependencies = (); name = iNVEST2; packageProductDependencies = {refs(['packageProduct'])}; productName = iNVEST2; productReference = {ident('product')}; productType = \"com.apple.product-type.application\";")
add("proxy", f"isa = PBXContainerItemProxy; containerPortal = {ident('project')}; proxyType = 1; remoteGlobalIDString = {ident('appTarget')}; remoteInfo = iNVEST2;")
add("testDependency", f"isa = PBXTargetDependency; target = {ident('appTarget')}; targetProxy = {ident('proxy')};")
add("testTarget", f"isa = PBXNativeTarget; buildConfigurationList = {ident('testConfigs')}; buildPhases = {refs(['testSources','testFrameworks','testResources'])}; buildRules = (); dependencies = {refs(['testDependency'])}; name = iNVEST2UITests; productName = iNVEST2UITests; productReference = {ident('testProduct')}; productType = \"com.apple.product-type.bundle.ui-testing\";")
add("project", f"isa = PBXProject; attributes = {{ BuildIndependentTargetsInParallel = YES; LastUpgradeCheck = 2700; TargetAttributes = {{ {ident('appTarget')} = {{ CreatedOnToolsVersion = 27.0; SystemCapabilities = {{ com.apple.InAppPurchase = {{ enabled = 1; }}; }}; }}; {ident('testTarget')} = {{ CreatedOnToolsVersion = 27.0; TestTargetID = {ident('appTarget')}; }}; }}; }}; buildConfigurationList = {ident('projectConfigs')}; compatibilityVersion = \"Xcode 14.0\"; developmentRegion = pt-BR; hasScannedForEncodings = 0; knownRegions = (\"pt-BR\",en,Base); mainGroup = {ident('main')}; packageReferences = {refs(['package'])}; productRefGroup = {ident('products')}; projectDirPath = \"\"; projectRoot = \"\"; targets = {refs(['appTarget','testTarget'])};")
for config in ["Debug", "Release"]:
    debug = config == "Debug"
    common = {"SDKROOT": "iphoneos", "IPHONEOS_DEPLOYMENT_TARGET": "17.0", "SWIFT_VERSION": "5.0", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG" if debug else "", "CLANG_ENABLE_MODULES": "YES", "ONLY_ACTIVE_ARCH": "YES" if debug else "NO", "SWIFT_OPTIMIZATION_LEVEL": "-Onone" if debug else "-O", "DEBUG_INFORMATION_FORMAT": "dwarf" if debug else "dwarf-with-dsym"}
    app = {"PRODUCT_BUNDLE_IDENTIFIER": "xiz.iNVEST", "DEVELOPMENT_TEAM": "G5V2U9XERF", "INFOPLIST_FILE": "iNVEST2/Resources/Info.plist", "CODE_SIGN_ENTITLEMENTS": "iNVEST2/Resources/iNVEST2.entitlements", "APS_ENVIRONMENT": "development", "ICLOUD_CONTAINER_ENVIRONMENT": "Development" if debug else "Production", "PRODUCT_NAME": "$(TARGET_NAME)", "MARKETING_VERSION": version["version"], "CURRENT_PROJECT_VERSION": str(version["build"]), "GENERATE_INFOPLIST_FILE": "YES", "INFOPLIST_KEY_CFBundleDisplayName": "iNVEST", "INFOPLIST_KEY_UILaunchScreen_Generation": "YES", "INFOPLIST_KEY_UIApplicationSceneManifest_Generation": "YES", "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone": "UIInterfaceOrientationPortrait", "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad": "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight", "TARGETED_DEVICE_FAMILY": "1,2", "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "CODE_SIGN_STYLE": "Automatic", "SWIFT_EMIT_LOC_STRINGS": "YES"}
    test = {"PRODUCT_BUNDLE_IDENTIFIER": "xiz.iNVEST.UITests", "PRODUCT_NAME": "$(TARGET_NAME)", "GENERATE_INFOPLIST_FILE": "YES", "TEST_TARGET_NAME": "iNVEST2", "TARGETED_DEVICE_FAMILY": "1,2", "CODE_SIGN_STYLE": "Automatic"}
    # These targets contain no App Intents declarations.
    for target in (app, test):
        target["LM_SKIP_METADATA_EXTRACTION"] = "YES"
    for kind, settings in [("project", common), ("app", app), ("test", test)]:
        fields = " ".join(f"{k} = {quote(v)};" for k, v in settings.items())
        add(kind + config, f"isa = XCBuildConfiguration; buildSettings = {{ {fields} }}; name = {config};")
for kind in ["project", "app", "test"]:
    add(kind + "Configs", f"isa = XCConfigurationList; buildConfigurations = {refs([kind+'Debug',kind+'Release'])}; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;")
(project / "project.pbxproj").write_text("// !$*UTF8*$!\n{ archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n" + "\n".join(objects) + f"\n}}; rootObject = {ident('project')}; }}\n")
schemes = project / "xcshareddata/xcschemes"
schemes.mkdir(parents=True, exist_ok=True)
appref = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ident("appTarget")}" BuildableName="iNVEST2.app" BlueprintName="iNVEST2" ReferencedContainer="container:iNVEST2.xcodeproj"/>'
testref = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ident("testTarget")}" BuildableName="iNVEST2UITests.xctest" BlueprintName="iNVEST2UITests" ReferencedContainer="container:iNVEST2.xcodeproj"/>'
(schemes / "iNVEST2.xcscheme").write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.7">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{appref}</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO">{testref}</TestableReference></Testables></TestAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{appref}</BuildableProductRunnable><StoreKitConfigurationFileReference identifier="../../{storekit}"/></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{appref}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>''')
print(project)
