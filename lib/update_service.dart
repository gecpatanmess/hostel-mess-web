import 'dart:convert';
import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

class AppUpdateService {
  static const String GITHUB_RAW_URL =
      "https://raw.githubusercontent.com/gecpatanmess/hostel-mess-web/master/version.json";
  static const String GITHUB_RELEASES_API_URL =
      "https://api.github.com/repos/gecpatanmess/hostel-mess-web/releases/latest";

  static bool _isChecking = false;
  static bool _isDialogOpen = false;
  static String? _shownVersionThisSession;

  static Future<void> checkForUpdate(BuildContext context) async {
    if (kIsWeb || _isChecking || _isDialogOpen) return;
    _isChecking = true;
    try {
      // Get current app version
      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version;

      final dio = Dio();
      dio.options.receiveTimeout = const Duration(seconds: 10);
      dio.options.sendTimeout = const Duration(seconds: 10);

      String latestVersion = '';
      String apkUrl = '';
      String iosUrl = '';
      bool isMandatory = false;

      // 1. Try GitHub Raw version.json (fastest, CDN cached, zero rate limits)
      try {
        final response = await dio.get(GITHUB_RAW_URL);
        if (response.data != null) {
          Map data;
          if (response.data is Map) {
            data = response.data;
          } else if (response.data is String) {
            data = jsonDecode(response.data);
          } else {
            data = {};
          }
          latestVersion = (data['version'] ?? '').toString().trim();
          apkUrl = (data['apk_url'] ?? '').toString().trim();
          iosUrl = (data['ios_url'] ?? '').toString().trim();
          isMandatory = data['is_mandatory'] == true;
        }
      } catch (e) {
        debugPrint("GitHub Raw version fetch failed: $e, falling back to Releases API");
      }

      // 2. Fallback to GitHub Releases API if needed
      if (latestVersion.isEmpty || apkUrl.isEmpty) {
        try {
          final response = await dio.get(
            GITHUB_RELEASES_API_URL,
            options: Options(headers: {'Accept': 'application/vnd.github.v3+json'}),
          );
          if (response.data != null && response.data is Map) {
            latestVersion = (response.data['tag_name'] ?? '')
                .toString()
                .replaceAll('v', '')
                .trim();
            final assets = response.data['assets'] as List? ?? [];
            for (var a in assets) {
              final name = (a['name'] ?? '').toString().toLowerCase();
              if (name.endsWith('.apk') && !name.contains('superadmin')) {
                apkUrl = (a['browser_download_url'] ?? '').toString();
                break;
              }
            }
          }
        } catch (e) {
          debugPrint("GitHub Releases API fetch error: $e");
        }
      }

      if (latestVersion.isEmpty || apkUrl.isEmpty) return;

      apkUrl = await _resolveAbiApkUrl(apkUrl);

      // Compare versions and prevent duplicate stacked or repeated same-session dialogs
      if (isUpdateAvailable(currentVersion, latestVersion)) {
        if (_shownVersionThisSession == latestVersion && !isMandatory) {
          return;
        }
        if (context.mounted && !_isDialogOpen) {
          _shownVersionThisSession = latestVersion;
          await _showUpdateDialog(
            context: context,
            version: latestVersion,
            apkUrl: apkUrl,
            iosUrl: iosUrl,
            isMandatory: isMandatory,
          );
        }
      }
    } catch (e) {
      debugPrint("Update check error: $e");
    } finally {
      _isChecking = false;
    }
  }

  /// Picks the device-matching split APK filename when using GitHub split-ABI releases.
  static Future<String> _resolveAbiApkUrl(String baseUrl) async {
    if (!Platform.isAndroid || !baseUrl.contains('app-arm64-v8a-release.apk')) {
      return baseUrl;
    }
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      final abis = info.supportedAbis;
      if (abis.contains('arm64-v8a')) return baseUrl;
      if (abis.contains('armeabi-v7a')) {
        return baseUrl.replaceFirst('app-arm64-v8a-release.apk', 'app-armeabi-v7a-release.apk');
      }
      if (abis.contains('x86_64')) {
        return baseUrl.replaceFirst('app-arm64-v8a-release.apk', 'app-x86_64-release.apk');
      }
    } catch (_) {}
    return baseUrl;
  }

  static bool isUpdateAvailable(String current, String latest) {
    try {
      final cClean = current.split('+').first.replaceAll(RegExp(r'[^0-9.]'), '');
      final lClean = latest.split('+').first.replaceAll(RegExp(r'[^0-9.]'), '');
      final v1 = cClean.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      final v2 = lClean.split('.').map((e) => int.tryParse(e) ?? 0).toList();

      for (int i = 0; i < 3; i++) {
        final currentPart = i < v1.length ? v1[i] : 0;
        final latestPart = i < v2.length ? v2[i] : 0;
        if (latestPart > currentPart) return true;
        if (latestPart < currentPart) return false;
      }
    } catch (_) {}
    return false;
  }

  static Future<void> _showUpdateDialog({
    required BuildContext context,
    required String version,
    required String apkUrl,
    required String iosUrl,
    required bool isMandatory,
  }) async {
    if (_isDialogOpen) return;
    _isDialogOpen = true;
    try {
      await showDialog(
        context: context,
        barrierDismissible: !isMandatory,
        builder: (BuildContext context) {
          return UpdateDialogWidget(
            version: version,
            apkUrl: apkUrl,
            iosUrl: iosUrl,
            isMandatory: isMandatory,
          );
        },
      );
    } finally {
      _isDialogOpen = false;
    }
  }
}

class UpdateDialogWidget extends StatefulWidget {
  final String version;
  final String apkUrl;
  final String iosUrl;
  final bool isMandatory;

  const UpdateDialogWidget({
    super.key,
    required this.version,
    required this.apkUrl,
    required this.iosUrl,
    required this.isMandatory,
  });

  @override
  State<UpdateDialogWidget> createState() => _UpdateDialogWidgetState();
}

class _UpdateDialogWidgetState extends State<UpdateDialogWidget> {
  bool isDownloading = false;
  double progress = 0.0;
  String statusMessage = "";

  Future<void> _handleUpdate() async {
    if (Platform.isIOS) {
      // iOS: Open App Store / TestFlight link
      final Uri uri = Uri.parse(widget.iosUrl);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Could not launch update link.")),
          );
        }
      }
    } else if (Platform.isAndroid) {
      // Android: In-App Download and Install
      await _downloadAndInstallAndroid();
    }
  }

  Future<void> _downloadAndInstallAndroid() async {
    setState(() {
      isDownloading = true;
      statusMessage = "Downloading update...";
      progress = 0.0;
    });

    try {
      // Use temporary directory - compatible with ALL Android versions (Android 5.0 to 14+)
      // Use getExternalStorageDirectory for better compatibility with Android Package Installer
      final tempDir = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
      final filePath = '${tempDir.path}/HostelMess_${widget.version}.apk';
      final file = File(filePath);

      // Remove existing temp update file if present
      if (await file.exists()) {
        await file.delete();
      }

      final dio = Dio();
      await dio.download(
        widget.apkUrl,
        filePath,
        onReceiveProgress: (received, total) {
          if (total != -1) {
            setState(() {
              progress = received / total;
            });
          }
        },
      );

      setState(() {
        statusMessage = "Opening installer...";
      });

      // Launch native Android Package Installer via OpenFilex
      final result = await OpenFilex.open(filePath);
      debugPrint("Installer launch result: ${result.message}");

      if (result.type != ResultType.done && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Could not open installer: ${result.message}")),
        );
      }
    } catch (e) {
      debugPrint("Download error: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Failed to download update. Please try again.")),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          isDownloading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isIOS = Platform.isIOS;

    return PopScope(
      canPop: !widget.isMandatory && !isDownloading,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.system_update_rounded, color: Color(0xFFB74300)),
            SizedBox(width: 10),
            Text('Update Available', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'A new version (${widget.version}) of the app is available.',
              style: const TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 12),
            if (isDownloading) ...[
              LinearProgressIndicator(
                value: progress > 0 ? progress : null,
                backgroundColor: Colors.grey.shade200,
                color: const Color(0xFFB74300),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    statusMessage,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  Text(
                    '${(progress * 100).toStringAsFixed(0)}%',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ] else ...[
              Text(
                isIOS
                    ? 'Tap below to update from the App Store.'
                    : 'Download and install the latest features directly.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ],
          ],
        ),
        actions: [
          if (!widget.isMandatory && !isDownloading)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Later', style: TextStyle(color: Colors.grey)),
            ),
          if (!isDownloading && Platform.isAndroid)
            TextButton(
              onPressed: () async {
                final uri = Uri.parse(widget.apkUrl);
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              child: const Text('Browser'),
            ),
          if (!isDownloading)
            ElevatedButton(
              onPressed: _handleUpdate,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFB74300),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(isIOS ? 'Open App Store' : 'Update Now'),
            ),
        ],
      ),
    );
  }
}
