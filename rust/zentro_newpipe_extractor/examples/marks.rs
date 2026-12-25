//! Measures how YouTube treats visitor marks: does one mark behave the same for
//! every video, how long does a change take. `cargo run --example marks`.

use std::collections::BTreeMap;
use std::sync::Arc;
use std::time::Instant;

use zentro_newpipe_extractor::model::Search;
use zentro_newpipe_extractor::youtube::{clients::VISIONOS, YouTube};
use zentro_newpipe_extractor::{Error, HttpClient, Provider, Unavailable};

const TOPICS: [&str; 12] = [
    "documentary", "minecraft", "новости", "cooking recipe", "football highlights", "piano concert", "программирование", "travel vlog", "physics lecture", "movie trailer",
    "stand up comedy", "car review",
];

fn times(name: &str, mut all: Vec<u128>) {
    all.sort();
    if !all.is_empty() {
        let at = |p: usize| all[(all.len() - 1) * p / 100];
        println!("{name}: n={} median={}ms p90={}ms p99={}ms max={}ms", all.len(), at(50), at(90), at(99), at(100));
    }
}

/// Works through [`count`] tasks, a few at once.
async fn spread<T: Send + 'static, F: std::future::Future<Output = T> + Send + 'static>(count: usize, make: impl Fn(usize) -> F) -> Vec<T> {
    let mut running = tokio::task::JoinSet::new();
    let (mut next, mut done) = (0, Vec::new());
    while next < count || !running.is_empty() {
        while next < count && running.len() < 6 {
            running.spawn(make(next));
            next += 1;
        }
        done.push(running.join_next().await.unwrap().unwrap());
    }
    done
}

#[tokio::main]
async fn main() {
    let http = HttpClient::new().unwrap();
    let catalogue = YouTube::new(http.clone());
    let mut ids = Vec::new();
    for topic in TOPICS {
        let page = catalogue.search(&Search { text: topic.into(), region: "US".into(), ..Search::default() }).await.unwrap();
        // The beginning of a very short video is all of it, so it proves nothing.
        ids.extend(page.videos.into_iter().filter(|v| !v.is_live && v.duration_seconds >= 180).map(|v| v.id));
    }
    ids.sort();
    ids.dedup();
    let ids = Arc::new(ids);
    println!("{} different videos of {} topics", ids.len(), TOPICS.len());

    // 1. The same mark on many videos.
    let (marks, each) = (40, 12);
    let rows = spread(marks, |m| {
        let (http, ids) = (http.clone(), ids.clone());
        async move {
            let youtube = YouTube::new(http);
            let t = Instant::now();
            let mark = youtube.visitor(&VISIONOS).await.unwrap();
            let fetch = t.elapsed().as_millis();
            let (mut whole, mut cut, mut other, mut took) = (0, 0, Vec::new(), Vec::new());
            for k in 0..each {
                let id = &ids[(m * each + k) % ids.len()];
                let t = Instant::now();
                match youtube.streams_with(&VISIONOS, &mark, id).await {
                    Ok(_) => whole += 1,
                    Err(Error::Unavailable(Unavailable::BotCheck, _)) => cut += 1,
                    Err(e) => other.push(format!("{id} {}", e.code())),
                }
                took.push(t.elapsed().as_millis());
            }
            (whole, cut, other, fetch, took)
        }
    })
    .await;
    let mut kinds = BTreeMap::new();
    let (mut fetch, mut took, mut others) = (vec![], vec![], vec![]);
    for (whole, cut, other, f, t) in rows {
        *kinds.entry(if cut == 0 { "always whole" } else if whole == 0 { "always cut" } else { "MIXED" }).or_insert(0) += 1;
        fetch.push(f);
        took.extend(t);
        others.extend(other);
    }
    println!("1. {marks} marks x {each} videos: {kinds:?}; refused for another reason: {others:?}");
    times("   a new mark", fetch);
    times("   streams with a mark", took);

    // 2. One mark for everything, as in the app.
    let youtube = Arc::new(YouTube::new(http.clone()));
    youtube.warm().await.unwrap();
    let mark = youtube.visitor(&VISIONOS).await.unwrap();
    let all = spread(ids.len(), |i| {
        let (youtube, ids) = (youtube.clone(), ids.clone());
        async move {
            let t = Instant::now();
            let result = youtube.resolve(&ids[i]).await;
            (result.map(|i| i.client).map_err(|e| format!("{} {e}", ids[i])), t.elapsed().as_millis())
        }
    })
    .await;
    let good = all.iter().filter(|(r, _)| r.as_deref() == Ok("VISIONOS")).count();
    println!("2. one mark for {} videos: {good} whole; same mark at the end: {}", ids.len(), mark == youtube.visitor(&VISIONOS).await.unwrap());
    all.iter().filter(|(r, _)| r.as_deref() != Ok("VISIONOS")).for_each(|(r, t)| println!("   {r:?} after {t}ms"));
    times("   with the mark ready", all.into_iter().filter(|(r, _)| r.is_ok()).map(|(_, t)| t).collect());

    // 3. The first video after the start, each time as a new visitor.
    let all = spread(100, |i| {
        let (http, ids) = (http.clone(), ids.clone());
        async move {
            let t = Instant::now();
            let result = YouTube::new(http).resolve(&ids[i * 7 % ids.len()]).await;
            (result.map(|i| i.client).unwrap_or_else(|e| e.code().to_owned()), t.elapsed().as_millis())
        }
    })
    .await;
    let mut kinds = BTreeMap::new();
    all.iter().for_each(|(k, _)| *kinds.entry(k.clone()).or_insert(0) += 1);
    println!("3. 100 new visitors: {kinds:?}");
    times("   from nothing to streams", all.into_iter().map(|(_, t)| t).collect());
}
