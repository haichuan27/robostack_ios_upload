import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:xml/xml.dart';

/// grid_map.yaml：分辨率与原点（米）
class GridInfo {
  final double resolution, originX, originY;
  GridInfo(this.resolution, this.originX, this.originY);

  static GridInfo parse(String yaml) {
    final res = double.parse(
        RegExp(r'resolution:\s*([-\d.eE]+)').firstMatch(yaml)!.group(1)!);
    final o = RegExp(r'origin:\s*\[\s*([-\d.eE]+)\s*,\s*([-\d.eE]+)')
        .firstMatch(yaml)!;
    return GridInfo(res, double.parse(o.group(1)!), double.parse(o.group(2)!));
  }
}

class RNode {
  int id, type;
  double x, y;
  bool visible;
  Map<String, String> tags;
  RNode(this.id, this.x, this.y, {this.type = 0, this.visible = true, Map<String, String>? tags})
      : tags = tags ?? {'yaw': '0'};
}

class RWay {
  int id, type;
  List<int> refs;
  bool visible;
  Map<String, String> tags;
  RWay(this.id, this.refs, {this.type = 0, this.visible = true, Map<String, String>? tags})
      : tags = tags ??
            {
              'speed_limit': '0.000',
              'turn_direction': '0',
              'oriented': '0',
              'discreteDist': '0.5',
              'work_type': '0',
            };
  bool get oneWay => tags['oriented'] == '1';
  set oneWay(bool v) => tags['oriented'] = v ? '1' : '0';
}

/// road_map.rdm 路网（类 OSM 的 XML）
class RoadMap {
  List<RNode> nodes = [];
  List<RWay> ways = [];

  static Map<String, String> _tags(XmlElement e) => {
        for (final t in e.findElements('tag'))
          t.getAttribute('k')!: t.getAttribute('v') ?? ''
      };

  static RoadMap parse(String xml) {
    final m = RoadMap();
    final root = XmlDocument.parse(xml).rootElement;
    for (final n in root.findElements('node')) {
      m.nodes.add(RNode(
        int.parse(n.getAttribute('id')!),
        double.parse(n.getAttribute('x')!),
        double.parse(n.getAttribute('y')!),
        type: int.parse(n.getAttribute('type') ?? '0'),
        visible: n.getAttribute('visible') != 'false',
        tags: _tags(n),
      ));
    }
    for (final w in root.findElements('way')) {
      m.ways.add(RWay(
        int.parse(w.getAttribute('id')!),
        [for (final nd in w.findElements('nd')) int.parse(nd.getAttribute('ref')!)],
        type: int.parse(w.getAttribute('type') ?? '0'),
        visible: w.getAttribute('visible') != 'false',
        tags: _tags(w),
      ));
    }
    return m;
  }

  /// 按原软件的排版输出，便于原软件和车端识别
  String serialize() {
    final b = StringBuffer('<?xml version="1.0"?>\n'
        '<rdm generator="map editor" upload="true" version="1.0">\n');
    String tags(Map<String, String> t) =>
        t.entries.map((e) => '\t\t<tag k="${e.key}" v="${e.value}" />\n').join();
    for (final n in nodes) {
      b.write('\t<node type="${n.type}" id="${n.id}" visible="${n.visible}" '
          'x="${_f(n.x)}" y="${_f(n.y)}">\n${tags(n.tags)}\t</node>\n');
    }
    for (final w in ways) {
      b.write('\t<way id="${w.id}" visible="${w.visible}" type="${w.type}">\n');
      for (final r in w.refs) {
        b.write('\t\t<nd ref="$r" />\n');
      }
      b.write('${tags(w.tags)}\t</way>\n');
    }
    b.write('</rdm>\n');
    return b.toString();
  }

  static String _f(double v) {
    final s = v.toStringAsPrecision(6);
    return s.contains('.') && !s.contains('e')
        ? s.replaceFirst(RegExp(r'\.?0+$'), '')
        : s;
  }

  RNode? node(int id) {
    for (final n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  int nextNodeId() => nodes.fold(-1, (m, n) => n.id > m ? n.id : m) + 1;
  int nextWayId() => ways.fold(-1, (m, w) => w.id > m ? w.id : m) + 1;

  bool hasWay(int a, int b) => ways.any((w) =>
      w.refs.length == 2 &&
      ((w.refs[0] == a && w.refs[1] == b) || (w.refs[0] == b && w.refs[1] == a)));

  void removeNode(int id) {
    nodes.removeWhere((n) => n.id == id);
    ways.removeWhere((w) => w.refs.contains(id));
  }
}

/// 一张完整地图：名称 + 底图 + 参数 + 路网
class MapBundle {
  final String name;
  final ui.Image image;
  final Uint8List pngBytes;
  final String yaml;
  final GridInfo grid;
  RoadMap road;
  MapBundle(this.name, this.image, this.pngBytes, this.yaml, this.road)
      : grid = GridInfo.parse(yaml);

  /// 米 → 图片像素（图片 y 轴向下，地图 y 轴向上）
  ui.Offset toPx(double x, double y) => ui.Offset(
      (x - grid.originX) / grid.resolution,
      image.height - (y - grid.originY) / grid.resolution);

  /// 图片像素 → 米
  (double, double) toM(ui.Offset p) => (
        p.dx * grid.resolution + grid.originX,
        (image.height - p.dy) * grid.resolution + grid.originY
      );

  static Future<MapBundle> load(
      String name, Uint8List png, String yaml, String rdm) async {
    final codec = await ui.instantiateImageCodec(png);
    final img = (await codec.getNextFrame()).image;
    return MapBundle(name, img, png, yaml, RoadMap.parse(rdm));
  }
}
