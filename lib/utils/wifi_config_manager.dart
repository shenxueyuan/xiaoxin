import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter/material.dart';
import 'package:wifi_iot/wifi_iot.dart';

/// WiFi配置管理器，负责管理WiFi连接和配置
class WiFiConfigManager {
  // 设备IP地址，通常是网关
  static const String _defaultDeviceIp = '192.168.4.1';

  // 连接超时时间(秒)
  static const int _connectionTimeout = 15;

  // 原生平台通道
  static const platform = MethodChannel('com.example.ai_bot/wifi_provision');

  /// 连接到WiFi网络
  Future<bool> connectToWifi(String ssid, String? password) async {
    try {
      debugPrint('尝试连接到WiFi: $ssid');

      // 检查WiFi权限
      if (!await checkWiFiPermission()) {
        debugPrint('WiFi权限未授予');
        return false;
      }

      // 检查WiFi是否开启
      if (!(await WiFiForIoTPlugin.isEnabled())) {
        debugPrint('WiFi未开启');
        return false;
      }

      // 优先使用原生方法连接（Android 10+ 有 bindProcessToNetwork，确保应用可以使用新网络）
      bool result = false;
      try {
        debugPrint('优先使用原生方法连接WiFi');
        final nativeResult = await platform.invokeMethod('connectToWiFi', {
          'ssid': ssid,
          'password': password ?? '',
        });
        result = nativeResult == true;
        debugPrint('使用原生方法连接结果: $result');
      } catch (e) {
        debugPrint('使用原生方法连接失败: $e');

        // 如果原生方法失败，尝试使用Flutter插件
        try {
          debugPrint('回退到使用Flutter插件连接WiFi');
          final NetworkSecurity security = (password == null || password.isEmpty)
              ? NetworkSecurity.NONE
              : NetworkSecurity.WPA;

          result = await WiFiForIoTPlugin.connect(
            ssid,
            password: password ?? '',
            joinOnce: true,
            security: security,
            timeoutInSeconds: _connectionTimeout,
          );
          debugPrint('使用Flutter插件连接结果: $result');
        } catch (e2) {
          debugPrint('使用Flutter插件连接失败: $e2');
          return false;
        }
      }

      if (!result) {
        debugPrint('WiFi连接失败');
        return false;
      }

      // 等待网络连接真正建立（需要更长时间）
      debugPrint('等待网络连接建立...');
      await Future.delayed(const Duration(seconds: 3));

      // 验证连接状态：检查是否能获取到正确的SSID
      for (int i = 0; i < 10; i++) {
        final currentSsid = await getCurrentWifiSSID();
        debugPrint('验证连接状态 (${i + 1}/10): 当前SSID=$currentSsid, 目标SSID=$ssid');

        if (currentSsid != null && currentSsid == ssid) {
          debugPrint('确认已连接到目标WiFi: $ssid');
          // 再等待一下，确保网络路由和DHCP完成
          await Future.delayed(const Duration(seconds: 2));
          return true;
        }

        // 等待后重试
        await Future.delayed(const Duration(milliseconds: 500));
      }

      debugPrint('连接验证失败：无法确认已连接到目标WiFi');
      return false;
    } catch (e) {
      debugPrint('连接WiFi出错: $e');
      return false;
    }
  }

  /// 检查WiFi权限
  Future<bool> checkWiFiPermission() async {
    if (Platform.isAndroid) {
      final locationPermission = await Permission.locationWhenInUse.status;
      if (!locationPermission.isGranted) {
        return false;
      }

      // Android 12+需要附近设备权限
      if (await Permission.nearbyWifiDevices.shouldShowRequestRationale) {
        final nearbyDevicesPermission = await Permission.nearbyWifiDevices.status;
        if (!nearbyDevicesPermission.isGranted) {
          return false;
        }
      }
    }
    return true;
  }

  /// 请求WiFi相关权限
  Future<bool> requestWiFiPermission() async {
    if (Platform.isAndroid) {
      final locationStatus = await Permission.locationWhenInUse.request();
      if (!locationStatus.isGranted) {
        return false;
      }

      // Android 12+需要附近设备权限
      if (await Permission.nearbyWifiDevices.shouldShowRequestRationale) {
        final nearbyDevicesStatus = await Permission.nearbyWifiDevices.request();
        if (!nearbyDevicesStatus.isGranted) {
          return false;
        }
      }
    }
    return true;
  }

  /// 获取设备IP地址
  Future<String> getDeviceIp() async {
    // 直接返回固定IP
    return '192.168.4.1';
  }

  /// 获取当前连接的WiFi SSID
  Future<String?> getCurrentWifiSSID() async {
    try {
      // 尝试使用Flutter插件获取当前SSID
      try {
        final ssid = await WiFiForIoTPlugin.getSSID();
        if (ssid != null && ssid.isNotEmpty && ssid != "<unknown ssid>") {
          return ssid;
        }
      } catch (e) {
        debugPrint('使用WiFiForIoTPlugin获取SSID失败: $e');
      }

      // 尝试使用原生方法获取SSID
      try {
        final ssid = await platform.invokeMethod('getCurrentWifiSSID');
        if (ssid != null && ssid.toString().isNotEmpty) {
          return ssid.toString();
        }
      } catch (e) {
        debugPrint('使用原生方法获取SSID失败: $e');
      }

      return null;
    } catch (e) {
      debugPrint('获取当前WiFi SSID出错: $e');
      return null;
    }
  }
}