import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';

void main() {
  runApp(const DiskEncryptApp());
}

class DiskEncryptApp extends StatelessWidget {
  const DiskEncryptApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '磁盘加密管理',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF607D8B)),
        useMaterial3: true,
      ),
      home: const DiskEncryptHome(),
    );
  }
}

class DmgInfo {
  final String path;
  final String name;
  final String size;
  final bool isEncrypted;

  DmgInfo({
    required this.path,
    required this.name,
    required this.size,
    required this.isEncrypted,
  });
}

class DiskEncryptHome extends StatefulWidget {
  const DiskEncryptHome({super.key});

  @override
  State<DiskEncryptHome> createState() => _DiskEncryptHomeState();
}

class _DiskEncryptHomeState extends State<DiskEncryptHome> {
  final List<DmgInfo> _dmgFiles = [];
  final List<String> _mountedVolumes = [];
  String _statusMessage = '';
  bool _isLoading = false;
  String? _selectedFolder;

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _sizeController = TextEditingController(text: '100');
  final TextEditingController _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _checkMountedVolumes();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _sizeController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _checkMountedVolumes() async {
    try {
      final result = await Process.run('ls', ['/Volumes/']);
      if (result.exitCode == 0) {
        setState(() {
          _mountedVolumes.clear();
          final volumes = (result.stdout as String).trim().split('\n');
          for (var v in volumes) {
            if (v.isNotEmpty) _mountedVolumes.add(v);
          }
        });
      }
    } catch (e) {
      // ignore
    }
  }

  Future<void> _selectFolder() async {
    String? selectedDirectory = await FilePicker.platform.getDirectoryPath();
    if (selectedDirectory != null) {
      setState(() {
        _selectedFolder = selectedDirectory;
        _statusMessage = '已选择文件夹: $selectedDirectory';
      });
      _scanForDmgFiles(selectedDirectory);
    }
  }

  Future<void> _scanForDmgFiles(String folder) async {
    setState(() {
      _isLoading = true;
      _dmgFiles.clear();
    });

    try {
      final dir = Directory(folder);
      final files = dir.listSync().whereType<File>();
      for (var file in files) {
        if (file.path.toLowerCase().endsWith('.dmg')) {
          final stat = file.statSync();
          final sizeStr = _formatSize(stat.size);
          final name = file.path.split('/').last;

          bool encrypted = false;
          try {
            final infoResult = await Process.run('hdiutil', ['imageinfo', file.path]);
            encrypted = (infoResult.stdout as String).contains('encrypted');
          } catch (e) {
            // ignore
          }

          _dmgFiles.add(DmgInfo(
            path: file.path,
            name: name,
            size: sizeStr,
            isEncrypted: encrypted,
          ));
        }
      }
      setState(() {
        _isLoading = false;
        _statusMessage = '找到 ${_dmgFiles.length} 个DMG文件';
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _statusMessage = '扫描失败: $e';
      });
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  Future<void> _createEncryptedDmg() async {
    final name = _nameController.text.trim();
    final size = _sizeController.text.trim();

    if (name.isEmpty || size.isEmpty) {
      setState(() => _statusMessage = '请输入名称和大小');
      return;
    }

    String? outputPath = await FilePicker.platform.saveFile(
      dialogTitle: '选择保存位置',
      fileName: '$name.dmg',
      type: FileType.any,
    );

    if (outputPath == null) return;

    setState(() {
      _isLoading = true;
      _statusMessage = '正在创建加密DMG...';
    });

    try {
      final result = await Process.run('hdiutil', [
        'create',
        '-encryption',
        '-size', '${size}m',
        '-fs', 'HFS+',
        '-volname', name,
        outputPath,
      ]);

      setState(() {
        _isLoading = false;
        if (result.exitCode == 0) {
          _statusMessage = '加密DMG创建成功: $outputPath';
          if (_selectedFolder != null) _scanForDmgFiles(_selectedFolder!);
        } else {
          _statusMessage = '创建失败: ${result.stderr}';
        }
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _statusMessage = '创建失败: $e';
      });
    }
  }

  Future<void> _mountDmg(String path) async {
    setState(() {
      _isLoading = true;
      _statusMessage = '正在挂载DMG...';
    });

    try {
      final result = await Process.run('hdiutil', ['attach', path]);
      setState(() {
        _isLoading = false;
        if (result.exitCode == 0) {
          _statusMessage = 'DMG挂载成功';
          _checkMountedVolumes();
        } else {
          _statusMessage = '挂载失败: ${result.stderr}';
        }
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _statusMessage = '挂载失败: $e';
      });
    }
  }

  Future<void> _ejectVolume(String volume) async {
    setState(() {
      _isLoading = true;
      _statusMessage = '正在弹出...';
    });

    try {
      final result = await Process.run('hdiutil', ['eject', '/Volumes/$volume']);
      setState(() {
        _isLoading = false;
        if (result.exitCode == 0) {
          _statusMessage = '已弹出: $volume';
          _checkMountedVolumes();
        } else {
          _statusMessage = '弹出失败: ${result.stderr}';
        }
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _statusMessage = '弹出失败: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('磁盘加密管理'),
        backgroundColor: const Color(0xFF607D8B),
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Create section
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('创建加密DMG', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _nameController,
                            decoration: const InputDecoration(
                              labelText: '卷名称',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 100,
                          child: TextField(
                            controller: _sizeController,
                            decoration: const InputDecoration(
                              labelText: '大小(MB)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            keyboardType: TextInputType.number,
                          ),
                        ),
                        const SizedBox(width: 12),
                        ElevatedButton.icon(
                          onPressed: _isLoading ? null : _createEncryptedDmg,
                          icon: const Icon(Icons.lock),
                          label: const Text('创建'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF607D8B),
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Action buttons
            Row(
              children: [
                ElevatedButton.icon(
                  onPressed: _isLoading ? null : _selectFolder,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('选择文件夹扫描'),
                ),
                const SizedBox(width: 12),
                if (_isLoading) const CircularProgressIndicator(),
              ],
            ),
            const SizedBox(height: 12),

            // Status
            if (_statusMessage.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(8),
                color: Colors.grey[200],
                width: double.infinity,
                child: Text(_statusMessage, style: const TextStyle(fontSize: 13)),
              ),
            const SizedBox(height: 12),

            // Mounted volumes
            if (_mountedVolumes.isNotEmpty) ...[
              const Text('已挂载的卷:', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: _mountedVolumes.map((v) => Chip(
                  label: Text(v),
                  deleteIcon: const Icon(Icons.eject, size: 18),
                  onDeleted: () => _ejectVolume(v),
                )).toList(),
              ),
              const SizedBox(height: 12),
            ],

            // DMG file list
            Expanded(
              child: _dmgFiles.isEmpty
                  ? Center(
                      child: Text(
                        _selectedFolder == null ? '请选择文件夹以扫描DMG文件' : '未找到DMG文件',
                        style: TextStyle(color: Colors.grey[600]),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _dmgFiles.length,
                      itemBuilder: (context, index) {
                        final dmg = _dmgFiles[index];
                        return Card(
                          child: ListTile(
                            leading: Icon(
                              dmg.isEncrypted ? Icons.lock : Icons.lock_open,
                              color: dmg.isEncrypted ? Colors.green : Colors.orange,
                            ),
                            title: Text(dmg.name),
                            subtitle: Text('大小: ${dmg.size} | ${dmg.isEncrypted ? "已加密" : "未加密"}'),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.play_arrow),
                                  tooltip: '挂载',
                                  onPressed: () => _mountDmg(dmg.path),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
