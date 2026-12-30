import '../youtube/models.dart';

/// Guesses a topic from the words in a title or a search query.
///
/// An import carries no category, so this is the only honest source of topics:
/// text without a known word stays unclassified and is never counted towards
/// any topic. Topic ids match the catalog's own (`music`, `gaming`, …).
abstract final class TopicClassifier {
  /// Matched against whole words.
  static const Map<String, Set<String>> _words = <String, Set<String>>{
    'music': <String>{
      'music', 'song', 'songs', 'lyrics', 'lyric', 'remix', 'album', 'feat', 'ft', 'acoustic', 'karaoke',
      'playlist', 'mv', 'lofi', 'ost', 'dj', 'vevo', 'клип', 'рэп', 'хит', 'хиты', 'lied',
      'musik', 'musique', 'chanson', 'música', 'canción', 'musica', 'canzone', 'muzyka', 'piosenka', 'şarkı',
      'müzik', 'letra', 'गाना', 'गाने', 'संगीत', 'кавер', 'cover', 'concert', 'konzert', 'koncert',
    },
    'gaming': <String>{
      'gameplay', 'gaming', 'game', 'games', 'gamer', 'minecraft', 'roblox', 'fortnite', 'gta', 'valorant',
      'speedrun', 'letsplay', 'playthrough', 'cs2', 'csgo', 'dota', 'pubg', 'genshin', 'playstation', 'xbox',
      'nintendo', 'zelda', 'pokemon', 'steam', 'esports', 'майнкрафт', 'дота', 'геймплей', 'гта', 'роблокс',
      'игра', 'игры', 'ігри', 'гра', 'spiel', 'spiele', 'jeu', 'jeux', 'juego', 'juegos', 'jogo', 'jogos',
      'giochi', 'gioco', 'gra', 'gry', 'oyun',
    },
    'news': <String>{
      'news', 'breaking', 'politics', 'election', 'новости', 'новини', 'политика', 'політика', 'nachrichten',
      'politik', 'actualités', 'actualité', 'noticias', 'política', 'notizie', 'telegiornale', 'wiadomości',
      'polityka', 'haber', 'haberler', 'notícias', 'समाचार', 'न्यूज़',
    },
    'movies': <String>{
      'movie', 'movies', 'trailer', 'teaser', 'film', 'films', 'cinema', 'episode', 'netflix', 'фильм',
      'фильмы', 'трейлер', 'сериал', 'кино', 'фільм', 'серіал', 'кіно', 'película', 'películas', 'serie',
      'filme', 'kino', 'bande-annonce', 'zwiastun', 'fragman', 'dizi', 'फिल्म',
    },
    'sports': <String>{
      'football', 'soccer', 'nba', 'nfl', 'ufc', 'mma', 'boxing', 'tennis', 'f1', 'fifa', 'uefa', 'goals',
      'highlights', 'workout', 'fitness', 'olympics', 'hockey', 'basketball', 'cricket', 'футбол', 'хоккей',
      'хокей', 'бокс', 'спорт', 'тренировка', 'тренування', 'матч', 'fußball', 'sport', 'fútbol', 'deportes',
      'calcio', 'piłka', 'mecz', 'futbol', 'maç', 'spor', 'futebol', 'esporte', 'क्रिकेट',
    },
    'comedy': <String>{
      'comedy', 'funny', 'prank', 'standup', 'sketch', 'parody', 'memes', 'meme', 'fails', 'юмор', 'приколы',
      'прикол', 'стендап', 'мемы', 'комедия', 'гумор', 'пародия', 'witzig', 'humour', 'humor', 'comedia',
      'commedia', 'śmieszne', 'kabaret', 'komik', 'komedi', 'comédia', 'कॉमेडी',
    },
    'science': <String>{
      'science', 'physics', 'space', 'nasa', 'astronomy', 'biology', 'chemistry', 'math', 'mathematics',
      'documentary', 'history', 'universe', 'quantum', 'наука', 'физика', 'космос', 'математика', 'химия',
      'биология', 'история', 'фізика', 'історія', 'документальный', 'wissenschaft', 'physik', 'espace',
      'ciencia', 'física', 'scienza', 'nauka', 'fizyka', 'bilim', 'uzay', 'ciência', 'विज्ञान',
    },
    'tech': <String>{
      'tech', 'technology', 'iphone', 'android', 'samsung', 'laptop', 'pc', 'gpu', 'cpu', 'nvidia', 'amd',
      'programming', 'python', 'javascript', 'coding', 'linux', 'windows', 'unboxing', 'smartphone', 'ai',
      'chatgpt', 'flutter', 'технологии', 'программирование', 'ноутбук', 'смартфон', 'нейросеть', 'нейросети',
      'технології', 'програмування', 'technik', 'programmieren', 'technologie', 'tecnología', 'tecnologia',
      'programación', 'programmazione', 'programowanie', 'teknoloji', 'yazılım', 'programação', 'टेक',
    },
  };

  /// Scripts written without spaces are matched as substrings.
  static const Map<String, List<String>> _substrings = <String, List<String>>{
    'music': <String>['音楽', '歌ってみた', '作業用bgm', '음악', '노래', '뮤직비디오'],
    'gaming': <String>['ゲーム', '実況', '게임', '마인크래프트'],
    'news': <String>['ニュース', '政治', '뉴스', '정치'],
    'movies': <String>['映画', '予告編', '영화', '예고편', '드라마'],
    'sports': <String>['サッカー', '野球', 'スポーツ', '축구', '야구', '스포츠'],
    'comedy': <String>['お笑い', 'コント', '코미디', '개그'],
    'science': <String>['科学', '宇宙', '과학', '우주'],
    'tech': <String>['プログラミング', 'スマホ', 'ガジェット', '프로그래밍', '스마트폰', '테크'],
  };

  static const List<String> topicIds = <String>[
    'music', 'gaming', 'news', 'movies', 'sports', 'comedy', 'science', 'tech',
  ];

  static final RegExp _separator = RegExp(r"[^\p{L}\p{M}\p{N}\-']+", unicode: true);

  /// The topic of the catalog when it is one of ours, otherwise a guess.
  static String? ofVideo(Video video) {
    return known(video.categoryId) ?? classify('${video.title} ${video.channelTitle}');
  }

  /// The one of our topics that a category of a source stands for.
  static String? known(String? categoryId) {
    final String? id = switch (categoryId) {
      'news-politics' => 'news',
      'film-animation' => 'movies',
      final String? other => other,
    };
    return topicIds.contains(id) ? id : null;
  }

  /// The best matching topic, or null when nothing (or nothing decisive)
  /// matched. A tie means the words do not tell, so it is not a guess we make.
  static String? classify(String text) {
    final String lower = text.toLowerCase();
    if (lower.trim().isEmpty) return null;
    final List<String> tokens = lower.split(_separator);
    String? best;
    int bestHits = 0;
    bool tie = false;
    for (final String topic in topicIds) {
      final Set<String> words = _words[topic]!;
      int hits = tokens.where(words.contains).toSet().length;
      for (final String part in _substrings[topic]!) {
        if (lower.contains(part)) hits++;
      }
      if (hits == 0) continue;
      if (hits > bestHits) {
        best = topic;
        bestHits = hits;
        tie = false;
      } else if (hits == bestHits) {
        tie = true;
      }
    }
    return tie ? null : best;
  }
}
