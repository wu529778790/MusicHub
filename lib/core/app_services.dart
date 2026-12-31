/// 应用级服务容器 —— 与 App 生命周期同长的状态集合（搜索/下载/播放/收藏/封面）。
///
/// UI 层各页通过 AppServices 拿同一份状态，替代旧版把引擎/下载器挂在页面 State
/// 里的做法（切页不丢状态，播放跨页连续）。
library;

import 'app_settings.dart';
import 'cover_cache.dart';
import 'favorites.dart';
import 'player.dart';
import 'download_manager.dart';
import 'history_store.dart';
import 'home_cache.dart';
import 'home_feed.dart';
import 'search_engine.dart';
import 'sources/http_session.dart';
import 'updater.dart';

class AppServices {
  final HttpSession session = HttpSession();
  final AppSettings settings = AppSettings();
  late final SearchEngine engine = SearchEngine(session: session);
  late final DownloadManager downloads =
      DownloadManager(session: session, settings: settings);
  late final HubPlayer hub = HubPlayer(downloads: downloads, recent: recentPlayed);
  late final HomeFeed homeFeed =
      HomeFeed(session: session, cache: HomeCacheStore());
  final FavoritesStore favorites = FavoritesStore();
  final SearchHistoryStore searchHistory = SearchHistoryStore();
  final RecentPlayedStore recentPlayed = RecentPlayedStore();
  late final CoverCache covers = CoverCache(session);
  late final Updater updater = Updater(downloads.downloader);

  void disposeAll() {
    hub.dispose();
    downloads.dispose();
    engine.dispose();
    homeFeed.dispose();
    favorites.dispose();
    searchHistory.dispose();
    recentPlayed.dispose();
    settings.dispose();
    updater.dispose();
    session.close();
  }
}
