#!/usr/bin/env python3
"""Offline structural checks. No archives, credentials, SDKs, or third-party modules needed."""
import json
import re
import struct
import xml.etree.ElementTree as ET
from pathlib import Path


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_project(text):
    """Parse the OpenStep dictionary/list/string subset used by this project."""
    pattern = re.compile(r'\s+|//[^\n]*|/\*.*?\*/|"(?:[^"\\]|\\.)*"|[A-Za-z0-9_./+-]+|[{}()=,;]', re.S)
    tokens = []
    position = 0
    for match in pattern.finditer(text):
        require(match.start() == position, f"Unknown pbxproj syntax at character {position}")
        position = match.end()
        token = match.group()
        if not token.isspace() and not token.startswith(("//", "/*")):
            tokens.append(token)
    require(position == len(text), "Truncated project")
    stream = iter(tokens)
    token = next(stream)

    def take(expected=None):
        nonlocal token
        require(token is not None, "Unexpected end of project")
        if expected is not None:
            require(token == expected, f"Expected {expected} in project")
        value = token
        token = next(stream, None)
        return json.loads(value) if value.startswith('"') else value

    def value():
        if token == "{":
            take()
            obj = {}
            while token != "}":
                key = take()
                require(key not in obj, f"Duplicate project field {key}")
                take("=")
                obj[key] = value()
                take(";")
            take("}")
            return obj
        if token == "(":
            take()
            items = []
            while token != ")":
                items.append(value())
                take(",")
            take(")")
            return items
        return take()

    root = value()
    require(token is None, "Trailing pbxproj tokens")
    return root


def check_project():
    directory = Path("MyWorld.xcodeproj")
    text = (directory / "project.pbxproj").read_text()
    plist = read_project(text)
    objects = plist["objects"]
    require(all(re.fullmatch("[0-9A-F]{24}", key) for key in objects), "Invalid object ID")
    refs = set(re.findall(r"\b[0-9A-F]{24}\b", text))
    require(refs == set(objects), "Unresolved Xcode reference")
    root = objects[plist["rootObject"]]
    require(root["isa"] == "PBXProject", "Missing PBXProject")
    paths = {}

    def resolve(key, folder):
        obj = objects[key]
        if obj.get("sourceTree") == "BUILT_PRODUCTS_DIR":
            return
        path = folder / obj.get("path", "")
        if obj["isa"] == "PBXGroup":
            for child in obj["children"]:
                resolve(child, path)
        else:
            require(path.exists(), f"Missing {path}")
            paths[key] = path

    resolve(root["mainGroup"], Path("."))
    targets = {objects[key]["name"]: key for key in root["targets"]}
    require(set(targets) == {"MyWorld", "MyWorldTests"}, "Unexpected target list")

    def settings(item):
        configs = objects[item["buildConfigurationList"]]["buildConfigurations"]
        require({objects[key]["name"] for key in configs} == {"Debug", "Release"}, "Configurations")
        return [objects[key]["buildSettings"] for key in configs]

    for config in settings(root):
        require(config["IPHONEOS_DEPLOYMENT_TARGET"] == "17.0", "Deployment target")
        require(config["SWIFT_VERSION"] == "5.0", "Swift language mode")
    sources = []
    for name, key in targets.items():
        target = objects[key]
        phases = [objects[p] for p in target["buildPhases"]]
        configs = settings(target)
        if name == "MyWorld":
            for config in configs:
                require(config["GENERATE_INFOPLIST_FILE"] == "YES", "Generated Info.plist")
                require(config.get("INFOPLIST_KEY_ITSAppUsesNonExemptEncryption") == "NO",
                        "Missing app export compliance setting")
        for phase_type in ("Sources", "Resources"):
            phase, = [p for p in phases if p["isa"] == "PBX" + phase_type + "BuildPhase"]
            actual = [paths[objects[build]["fileRef"]] for build in phase["files"]]
            suffix = "*.swift" if phase_type == "Sources" else "*.xcassets"
            expected = sorted(Path(name).rglob(suffix))
            require(expected == sorted(actual), f"{name}/{phase_type} files or membership mismatch")
            if phase_type == "Sources":
                sources.extend(expected)
                print(f"{name}: {len(expected)} source files, membership OK")
    test_target = objects[targets["MyWorldTests"]]
    dependency, = test_target["dependencies"]
    require(objects[dependency]["target"] == targets["MyWorld"], "Incorrect test dependency")
    scheme = ET.parse(directory / "xcshareddata/xcschemes/MyWorld.xcscheme")
    for item in scheme.iter("BuildableReference"):
        key = targets[item.get("BlueprintName")]
        require(key == item.get("BlueprintIdentifier"), "Scheme reference mismatch")
        product = objects[objects[key]["productReference"]]["path"]
        require(product == item.get("BuildableName"), "Scheme product mismatch")
    require(scheme.find(".//TestableReference/BuildableReference").get("BlueprintName") == "MyWorldTests",
            "Test target missing from scheme")
    print(f"OpenStep, {len(objects)} objects, build settings and shared scheme OK")
    return sources


def swift_code(text, path):
    """Keep code, including interpolations, while skipping comments and literals."""
    stack = []
    parts = []
    i = 0
    literal = None
    while i < len(text):
        if literal:
            quote, hashes = literal
            if text.startswith(quote + hashes, i):
                i += len(quote + hashes)
                literal = None
            elif text.startswith("\\" + hashes, i):
                i += len(hashes) + 1
                if text.startswith("(", i):
                    stack.append((")", literal))
                    literal = None
                i += 1
            else:
                i += 1
            continue
        if text.startswith("//", i):
            i = text.find("\n", i)
            if i < 0:
                break
            continue
        if text.startswith("/*", i):
            end = text.find("*/", i + 2)
            require(end != -1, f"{path}: unterminated comment")
            i = end + 2
            continue
        if text[i] in '#"':
            start = re.match(r'(#*)("""|")', text[i:])
            if start:
                literal = (start[2], start[1])
                parts.append(" ")
                i += len(start[0])
                continue
        char = text[i]
        if char in "({[":
            stack.append((dict(zip("({[", ")}]"))[char], None))
        if char in ")}]":
            line = text.count("\n", 0, i) + 1
            require(stack and stack[-1][0] == char, f"{path}:{line} mismatched delimiter")
            _, literal = stack.pop()
        parts.append(char)
        i += 1
    require(not stack and literal is None, f"{path}: unterminated string or delimiter")
    return "".join(parts)


# SDK names and generic parameters used here. This is an identifier lint, not a type checker.
EXTERNAL = set("""
AVAudioSession AVFoundation AVPlayer AVPlayerItem AVPlayerItemDidPlayToEndTime
AVPlayerItemFailedToPlayToEndTime AVPlayerItemNewErrorLogEntry AVPlayerItemVideoOutput AVPlayerLayer AVURLAsset
AVURLAssetHTTPCookiesKey Any AnyClass AnyLayout App Array Bindable Binding Bool Bundle Button CFData
CFDictionary CFString CFTypeRef CGFloat CGImageSourceCreateThumbnailAtIndex CGImageSourceCreateWithData
CGImageSourceGetStatusAtIndex ObservationIgnored
AVMutableComposition CancellationError CheckedContinuation Never Result UIGraphicsImageRenderer
CGAffineTransform CGRect CGSize CIContext CIImage CMTime Calendar Capsule CaseIterable Circle Codable CodingKey Color Combine Content CoreImage
ContentMode ContentUnavailableView Context Data Date Decodable Decoder DecodingError Dictionary Divider
Double DragGesture Encodable Environment Equatable Error FileManager FocusState ForEach Form Foundation
GeometryReader Gesture GestureState GridItem Group HStack HStackLayout HTTPCookie HTTPURLResponse Hashable Identifiable Image
ImageIO Int Int64 JSONDecoder JSONEncoder Key KeyedDecodingContainer Label LazyHStack LazyVGrid LazyVStack
LinearGradient MainActor Menu MyWorld NSCache NSObject NSString NavigationLink NavigationStack Notification
NotificationCenter Observable Observation Optional Picker ProgressView ProposedViewSize Rectangle
Range RoundedRectangle RunLoop Scene ScrollView ScrollViewReader SecItemAdd SecItemCopyMatching SecItemDelete
SecItemUpdate Section SecureField Security Self Sendable Set Spacer State String SwiftUI TabView TapGesture Task
Text TextField Timer ToolbarItem UIColor UIImage UIImageView UIKit UIScrollView UIScrollViewDelegate
UITapGestureRecognizer UIView UIViewRepresentable UInt64 UnevenRoundedRectangle URL URLError URLProtocol URLRequest URLSession URLSessionConfiguration
URLSessionTask URLSessionTaskDelegate UUID VStack VStackLayout Value View ViewBuilder Void WindowGroup
XCTAssertEqual XCTAssertNil XCTAssertThrowsError XCTAssertTrue XCTUnwrap XCTFail XCTest XCTestCase ZStack
""".split())


def check_swift(paths):
    texts = {p: p.read_text() for p in paths}
    code = {p: swift_code(text, p) for p, text in texts.items()}
    app_code = "\n".join(source for path, source in code.items() if path.parts[0] == "MyWorld")
    all_code = "\n".join(code.values())
    # A declaration or route reference in a test cannot satisfy the application target.
    declarations = re.compile(r"\b(?:struct|class|actor|enum|protocol|typealias)\s+([A-Z]\w*)")
    app_types = set(declarations.findall(app_code))
    types = set(declarations.findall(all_code))
    for path, source in code.items():
        visible = app_types if path.parts[0] == "MyWorld" else types
        unknown = set(re.findall(r"\b[A-Z]\w*", source)) - visible - EXTERNAL
        require(not unknown, f"{path}: unknown type-like identifiers " + ", ".join(sorted(unknown)))
    require(all_code.count("@main") == 1, "Need a single application entry")
    tabs = code[Path("MyWorld/Views/WorldTabs.swift")]
    require(tabs.count(".tabItem") == 5, "Tab count")
    cases = set(re.findall(r"case (\w+)", tabs.split("enum Route:")[1].split("}")[0]))
    destinations = set(re.findall(r"case \.(\w+)", tabs.split("switch route")[1]))
    links = set(re.findall(r"\bRoute\.(\w+)", app_code)) - {"self"}
    require(cases == destinations == links, "Route mismatch or unreachable destination")
    require(not re.search(r"\b(?:print|debugPrint|NSLog|UserDefaults|dump)\b", all_code), "Logging or defaults")
    for path, source in texts.items():
        require(not re.search(r'[?&](?:t|token)=|tgdrive=[^"]', source), f"{path}: unsafe auth string")
    tests = len(re.findall(r"\bfunc test\w+\(", all_code))
    print(f"Swift delimiters, {len(types)} local type names, {len(cases)} routes and auth lint OK")
    print(f"{tests} XCTest methods found (execution requires Xcode)")


def check_assets():
    assets = Path("MyWorld/Assets.xcassets")
    for path in assets.rglob("Contents.json"):
        json.loads(path.read_text())
    icons = assets / "AppIcon.appiconset"
    meta = json.loads((icons / "Contents.json").read_text())["images"][0]
    data = (icons / meta["filename"]).read_bytes()
    require(data[:8] == b"\x89PNG\r\n\x1a\n", "Not a PNG")
    require(struct.unpack(">IIBB", data[16:26]) == (1024, 1024, 8, 2), "AppIcon needs 1024px RGB")
    print("Asset catalog and icon header OK")


if __name__ == "__main__":
    check_swift(check_project())
    check_assets()
