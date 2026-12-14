import 'package:shared_preferences/shared_preferences.dart';

/// 全局配置：机器人地址、插件端口、rosbridge 端口、ROS 话题/服务名。
/// 全部可在「连接设置」里改，保存在手机本地（shared_preferences）。
class AppConfig {
  /// 机器人地址不再写死默认值：不同现场/批次的地址不同（常见 192.168.x.x 或 10.x.x.x），首次打开会引导填写。
  String robotIp = '';
  int navtoolPort = 8632;
  int rosbridgePort = 9090;

  /// 插件访问密码（插件开启密码模式时填写；没开就留空）。
  /// 存在手机本 App 的私有存储里，其他 App 读不到，但换手机/重装后需要重新输入。
  String navtoolPassword = '';

  /// 建图实时地图话题（nav_msgs/OccupancyGrid），例如 /slam/grid_map
  String mapTopic = '';
  /// 机器人位姿话题（geometry_msgs/PoseStamped / PoseWithCovarianceStamped / nav_msgs/Odometry）
  String poseTopic = '';
  /// 建图开始/结束/保存地图服务（std_srvs/Empty 或 std_srvs/SetBool）
  String startMappingService = '';
  String stopMappingService = '';
  String saveMapService = '';
  /// 保存地图时使用的名字（部分保存服务需要此参数；留空则调用空参数）
  String mapSaveName = '';

  static final AppConfig instance = AppConfig._();
  AppConfig._();

  static const _kIp = 'robot_ip';
  static const _kNavPort = 'navtool_port';
  static const _kRosPort = 'rosbridge_port';
  static const _kNavPwd = 'navtool_password';
  static const _kMapTopic = 'map_topic';
  static const _kPoseTopic = 'pose_topic';
  static const _kStartMapping = 'start_mapping_service';
  static const _kStopMapping = 'stop_mapping_service';
  static const _kSaveMap = 'save_map_service';
  static const _kMapName = 'map_save_name';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    robotIp = p.getString(_kIp) ?? robotIp;
    navtoolPort = p.getInt(_kNavPort) ?? navtoolPort;
    rosbridgePort = p.getInt(_kRosPort) ?? rosbridgePort;
    navtoolPassword = p.getString(_kNavPwd) ?? navtoolPassword;
    mapTopic = p.getString(_kMapTopic) ?? mapTopic;
    poseTopic = p.getString(_kPoseTopic) ?? poseTopic;
    startMappingService = p.getString(_kStartMapping) ?? startMappingService;
    stopMappingService = p.getString(_kStopMapping) ?? stopMappingService;
    saveMapService = p.getString(_kSaveMap) ?? saveMapService;
    mapSaveName = p.getString(_kMapName) ?? mapSaveName;
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kIp, robotIp);
    await p.setInt(_kNavPort, navtoolPort);
    await p.setInt(_kRosPort, rosbridgePort);
    await p.setString(_kNavPwd, navtoolPassword);
    await p.setString(_kMapTopic, mapTopic);
    await p.setString(_kPoseTopic, poseTopic);
    await p.setString(_kStartMapping, startMappingService);
    await p.setString(_kStopMapping, stopMappingService);
    await p.setString(_kSaveMap, saveMapService);
    await p.setString(_kMapName, mapSaveName);
  }

  String get navtoolBase => 'http://$robotIp:$navtoolPort';
  String get rosbridgeUrl => 'ws://$robotIp:$rosbridgePort';
}
