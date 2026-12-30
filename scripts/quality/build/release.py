"""Inspect local verification builds. This is not Developer ID or notarization evidence."""
import hashlib
import plistlib

DEVELOPMENT_ID = "local.snaprill.screenpin.development"
PREVIEW_ID = "local.snaprill.screenpin.preview"
DEVELOPMENT_FLAG = "VISTEL_DEVELOPMENT"
PROBES = (b"--check-screen-recording", b"--check-scroll-access")


def check_identity(settings, configuration, target):
    debug = configuration == "Debug"
    app = target == "VistelApp"
    expected = (DEVELOPMENT_ID if debug else PREVIEW_ID) + ("" if app else ".tests")
    errors = []
    prefix = configuration + "/" + target + ": "
    if settings.get("PRODUCT_BUNDLE_IDENTIFIER") != expected:
        errors.append(prefix + "unexpected bundle identifier")
    if not app:
        return errors
    if settings.get("ENABLE_HARDENED_RUNTIME") != "YES":
        errors.append(prefix + "Hardened Runtime required")
    flags = settings.get("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "").split()
    if (DEVELOPMENT_FLAG in flags) != debug:
        errors.append(prefix + "incorrect development diagnostics condition")
    if not debug and settings.get("ENABLE_TESTABILITY") == "YES":
        errors.append(prefix + "testability enabled in Release")
    return errors


def inspect_product(bundle, configuration, *, distribution_id=None):
    """Check the built plist and app code, including Xcode's optional Debug dylib."""
    debug = configuration == "Debug"
    expected = DEVELOPMENT_ID if debug else (distribution_id or PREVIEW_ID)
    contents = bundle / "Contents"
    errors = []
    try:
        info = plistlib.loads((contents / "Info.plist").read_bytes())
        if not isinstance(info, dict):
            return ["invalid product plist"], {}
        for key, value in {"CFBundleIdentifier": expected, "CFBundleExecutable": "Vistel",
                           "CFBundleName": "Vistel", "CFBundleDisplayName": "Vistel",
                           "CFBundleIconFile": "AppIcon", "CFBundlePackageType": "APPL", "LSUIElement": True,
                           "LSMinimumSystemVersion": "14.4"}.items():
            if info.get(key) != value:
                errors.append(configuration + ": incorrect " + key)
        for key in ("CFBundleShortVersionString", "CFBundleVersion"):
            if not isinstance(info.get(key), str) or not info[key].strip():
                errors.append(configuration + ": missing " + key)
        executable = (contents / "MacOS/Vistel").read_bytes()
        dylib = contents / "MacOS/Vistel.debug.dylib"
        code = executable
        if dylib.exists():
            if not debug:
                errors.append("Release contains Debug dylib")
            code += dylib.read_bytes()
        if not executable:
            errors.append(configuration + ": empty app executable")
        for probe in PROBES:
            if (probe in code) != debug:
                errors.append(configuration + ": unexpected visibility of " + probe.decode())
        if not debug and DEVELOPMENT_ID.encode() in code:
            errors.append("Release contains development identifier")
        if distribution_id and PREVIEW_ID.encode() in code:
            errors.append("Distribution contains preview identifier")
        metadata = {"bundle_id": info.get("CFBundleIdentifier"),
                    "version": info.get("CFBundleShortVersionString"), "build": info.get("CFBundleVersion"),
                    "executable_sha256": hashlib.sha256(executable).hexdigest()}
        return errors, metadata
    except (OSError, ValueError, plistlib.InvalidFileException) as error:
        return [configuration + ": cannot inspect product: " + str(error)], {}
