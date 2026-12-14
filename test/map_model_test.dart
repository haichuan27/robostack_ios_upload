// 纯 Dart 单元测试：路网 RDM 解析 / 输出 / 编辑逻辑（不依赖任何原生插件，
// 所以 Android、iOS、Windows 上都能直接跑 `flutter test`）。

import 'package:flutter_test/flutter_test.dart';
import 'package:robostack_mobile/map_model.dart';

const _rdm = '''<?xml version="1.0"?>
<rdm generator="map editor" upload="true" version="1.0">
	<node type="0" id="0" visible="true" x="-0.614537" y="0.35963">
		<tag k="yaw" v="0" />
	</node>
	<node type="0" id="1" visible="true" x="1.5" y="2.25">
		<tag k="yaw" v="1.57" />
	</node>
	<way id="0" visible="true" type="0">
		<nd ref="0" />
		<nd ref="1" />
		<tag k="oriented" v="1" />
		<tag k="speed_limit" v="0.500" />
	</way>
</rdm>
''';

const _yaml = '''
image: ./grid_map.png
resolution: 0.1
origin: [-20, -20, 0.000000]
negate: 0
occupied_thresh: 0.6
free_thresh: 0.4
''';

void main() {
  group('GridInfo', () {
    test('解析分辨率与原点', () {
      final g = GridInfo.parse(_yaml);
      expect(g.resolution, 0.1);
      expect(g.originX, -20.0);
      expect(g.originY, -20.0);
    });

    test('科学计数法也能解析', () {
      final g = GridInfo.parse('resolution: 5e-2\norigin: [-1.5e1, 2.5, 0]\n');
      expect(g.resolution, 0.05);
      expect(g.originX, -15.0);
      expect(g.originY, 2.5);
    });
  });

  group('RoadMap', () {
    test('解析节点、连线与标签', () {
      final m = RoadMap.parse(_rdm);
      expect(m.nodes.length, 2);
      expect(m.ways.length, 1);
      expect(m.node(0)!.x, -0.614537);
      expect(m.node(1)!.tags['yaw'], '1.57');
      expect(m.ways.first.refs, [0, 1]);
      expect(m.ways.first.oneWay, isTrue);
    });

    test('往返序列化后结构不变', () {
      final m = RoadMap.parse(_rdm);
      final again = RoadMap.parse(m.serialize());
      expect(again.nodes.length, m.nodes.length);
      expect(again.ways.length, m.ways.length);
      for (var i = 0; i < m.nodes.length; i++) {
        expect(again.nodes[i].id, m.nodes[i].id);
        expect(again.nodes[i].x, closeTo(m.nodes[i].x, 1e-5));
        expect(again.nodes[i].y, closeTo(m.nodes[i].y, 1e-5));
      }
      expect(again.ways.first.refs, m.ways.first.refs);
      expect(again.ways.first.oneWay, isTrue);
    });

    test('新 id 从最大值 +1 开始', () {
      final m = RoadMap.parse(_rdm);
      expect(m.nextNodeId(), 2);
      expect(m.nextWayId(), 1);
    });

    test('能识别已存在的连线', () {
      final m = RoadMap.parse(_rdm);
      expect(m.hasWay(0, 1), isTrue);
      expect(m.hasWay(1, 0), isTrue);
      expect(m.hasWay(0, 99), isFalse);
    });

    test('删节点会连带删掉相关连线', () {
      final m = RoadMap.parse(_rdm);
      m.removeNode(0);
      expect(m.nodes.length, 1);
      expect(m.ways, isEmpty);
    });

    test('单向标记可切换', () {
      final m = RoadMap.parse(_rdm);
      final w = m.ways.first;
      w.oneWay = false;
      expect(m.serialize(), contains('k="oriented" v="0"'));
      w.oneWay = true;
      expect(RoadMap.parse(m.serialize()).ways.first.oneWay, isTrue);
    });

    test('空路网也能解析与输出', () {
      final m = RoadMap.parse('<rdm version="1.0"></rdm>');
      expect(m.nodes, isEmpty);
      expect(RoadMap.parse(m.serialize()).nodes, isEmpty);
    });
  });
}
