import 'package:flutter/material.dart';

import 'ui/theme.dart';

void main() {
  runApp(const MusicHubApp());
}

class MusicHubApp extends StatelessWidget {
  const MusicHubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MusicHub',
      debugShowCheckedModeBanner: false,
      theme: buildHubTheme(),
      home: const SearchPage(),
    );
  }
}

/// 搜索页占位 —— 先把骨架与主题跑起来，核心链路（源协议 → 搜索 → 边下边播）随后接入。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          // 顶栏：标题 + 搜索框
          Container(
            color: HubColors.bgAlt,
            padding: const EdgeInsets.fromLTRB(
                HubSpace.s4, HubSpace.s4, HubSpace.s4, HubSpace.s3),
            child: SafeArea(
              bottom: false,
              child: Row(
                children: [
                  Text(
                    'MusicHub',
                    style: TextStyle(
                      fontSize: HubFont.title,
                      fontWeight: FontWeight.w600,
                      color: HubColors.txt,
                    ),
                  ),
                  const SizedBox(width: HubSpace.s4),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      onSubmitted: (_) => _search(),
                      decoration: const InputDecoration(
                        hintText: '搜索歌名、歌手、专辑',
                        prefixIcon: Icon(Icons.search, color: HubColors.txtDim),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // 结果区（占位）
          Expanded(
            child: Center(
              child: Text(
                '搜索结果会显示在这里',
                style: TextStyle(color: HubColors.txtDim, fontSize: HubFont.body),
              ),
            ),
          ),
          // 底部播放条（占位）
          Container(
            color: HubColors.bgSide,
            padding: const EdgeInsets.symmetric(
                horizontal: HubSpace.s4, vertical: HubSpace.s3),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  const Icon(Icons.music_note, color: HubColors.txtDim),
                  const SizedBox(width: HubSpace.s2),
                  Text(
                    '尚未播放',
                    style: TextStyle(color: HubColors.txtDim, fontSize: HubFont.body),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () {},
                    icon: const Icon(Icons.play_arrow, color: HubColors.txt),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _search() {
    final kw = _controller.text.trim();
    if (kw.isEmpty) return;
    // TODO(core)：接 SourceClient.search —— 源协议客户端已在 lib/core 就绪。
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('搜索「$kw」——等待接入源服务')),
    );
  }
}
