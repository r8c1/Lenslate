"""Create a single stable Sparkle channel and sign the exact bytes served by Pages."""
import email.utils
import subprocess
import xml.etree.ElementTree as ET

NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", NS)


def sparkle(name):
    return "{%s}%s" % (NS, name)


def sign(tool, account, path, *, signature=None, verify=False, test_key=None):
    args = [str(tool)]
    if test_key is None:
        args.extend(["--account", account])
    else:
        args.extend(["--ed-key-file", "-"])
    args.extend(["--verify" if verify else "-p", str(path)])
    if signature:
        args.append(signature)
    return subprocess.check_output(args, input=test_key).decode().strip()


def make_feed(info, archive, url, notes, output, tool, *, test_key=None):
    bundle = info["CFBundleIdentifier"]
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    signature = sign(tool, bundle, archive, test_key=test_key)
    sign(tool, bundle, archive, signature=signature, verify=True, test_key=test_key)
    root = ET.Element("rss", version="2.0")
    channel = ET.SubElement(root, "channel")
    ET.SubElement(channel, "title").text = info["CFBundleDisplayName"] + " · 版本更新"
    ET.SubElement(channel, "language").text = "zh-CN"
    ET.SubElement(channel, sparkle("bundleIdentifier")).text = bundle
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = info["CFBundleDisplayName"] + " " + version
    ET.SubElement(item, "pubDate").text = email.utils.formatdate(usegmt=True)
    ET.SubElement(item, sparkle("version")).text = build
    ET.SubElement(item, sparkle("shortVersionString")).text = version
    ET.SubElement(item, sparkle("minimumSystemVersion")).text = info["LSMinimumSystemVersion"]
    ET.SubElement(item, "description", {sparkle("format"): "plain-text"}).text = notes.strip()
    ET.SubElement(item, "enclosure", {
        "url":url, "length":str(archive.stat().st_size),
        "type":"application/octet-stream", sparkle("edSignature"):signature
    })
    ET.indent(root)
    ET.ElementTree(root).write(output, encoding="utf-8", xml_declaration=True)
    sign(tool, bundle, output, test_key=test_key)
    sign(tool, bundle, output, verify=True, test_key=test_key)
    ET.parse(output)
