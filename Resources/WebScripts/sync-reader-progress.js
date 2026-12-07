const expectedURL = new URL(readerURL).href;
if (location.origin !== 'https://weread.qq.com' || location.href !== expectedURL) return false;

// shortcut: use the reader's Vue component and store action until WeRead exposes a public progress API.
const components = [document.getElementById('app')?.__vue__];
let reader;
while (components.length) {
    const component = components.pop();
    if (!component?.$el?.isConnected) continue;
    if (component.needReportReadingProgress && typeof component.computeProgressData === 'function') {
        reader = component;
        break;
    }
    components.push(...(component.$children ?? []));
}
const store = reader?.$store;
const state = store?.state?.reader;
const bookId = state?.bookId;
const vid = reader?.user?.vid;
if (!bookId || !vid) return false;

function currentPosition() {
    if (location.href !== expectedURL || store.state.reader.bookId !== bookId ||
        reader.user?.vid !== vid || !reader.$el.isConnected || !reader.needReportReadingProgress) return null;
    const { currentChapter, chapterContentState } = store.state.reader;
    const chapterUid = currentChapter?.chapterUid;
    if (!Number.isSafeInteger(chapterUid) || chapterUid <= 0) return null;
    if (reader.isPDFBookType) {
        const pdf = reader.$refs?.readerPdfViewer;
        if (!pdf?.pageCount || pdf.shouldShowLoading || pdf.shouldShowError || pdf.currentShowingPageIdx + 1 !== chapterUid) return null;
        return { chapterUid, chapterOffset: currentChapter.chapterOffset ?? 0, progressData: null };
    }
    if (chapterContentState !== 'DONE') return null;
    const progressData = reader.computeProgressData();
    if (!progressData || !Number.isSafeInteger(progressData.offset) || progressData.offset < 0 ||
        typeof progressData.content !== 'string' || !Number.isFinite(progressData.progress)) return null;
    return { chapterUid, chapterOffset: progressData.offset, progressData };
}

const position = currentPosition();
if (!position) return false;
const samePosition = (a, b) => Boolean(a && b && a.chapterUid === b.chapterUid && a.chapterOffset === b.chapterOffset);

async function readCloudPosition() {
    const query = new URLSearchParams({ bookId });
    const abort = new AbortController();
    const timer = setTimeout(() => abort.abort(), 4000);
    try {
        const response = await fetch('/web/book/getProgress?' + query, { cache: 'no-store', signal: abort.signal });
        if (!response.ok) throw new Error('Progress request failed');
        const data = await response.json();
        if (!data || data.errCode || (data.bookId == null ? !data.book : String(data.bookId) !== String(bookId))) {
            throw new Error('Invalid progress response');
        }
        const book = store.getters.isDynamicPDF && store.getters.isTreatAsOtherTypeBook ? data.book?.otherType : data.book;
        if (!book?.chapterUid) return null;
        const { chapterUid, chapterOffset = 0, updateTime } = book;
        if (![chapterUid, chapterOffset, updateTime].every(Number.isSafeInteger)) throw new Error('Invalid reading position');
        return { chapterUid, chapterOffset, updateTime };
    } finally {
        clearTimeout(timer);
    }
}

const sync = globalThis.__weReadDrawerProgressSync ??= {};
const task = Promise.resolve(sync.task).then(async () => {
    if (sync.task !== task || !samePosition(position, currentPosition())) return false;
    const previous = sync.baseline;
    const local = state.progress?.book;
    const baseline = previous?.bookId === bookId && previous.vid === vid
        ? previous : { bookId, vid, updateTime: local?.updateTime ?? 0, cloud: local };
    // Keep the pre-write version because WeRead updates its store before the network write succeeds.
    sync.baseline = baseline;
    const cloud = await readCloudPosition();
    if (sync.task !== task || !samePosition(position, currentPosition())) return false;
    const newerCloudPosition = cloud && !samePosition(cloud, baseline.cloud) && cloud.updateTime >= baseline.updateTime;
    if (samePosition(position, cloud) || newerCloudPosition) {
        sync.baseline = null;
        return true;
    }

    sync.baseline = { bookId, vid, updateTime: cloud?.updateTime ?? 0, cloud };
    await store.dispatch('fetchReaderBookRead', { vid, progressData: position.progressData });
    const saved = await readCloudPosition();
    if (!samePosition(position, saved)) return false;
    sync.baseline = null;
    return sync.task === task && samePosition(position, currentPosition());
}).catch(() => false);
sync.task = task;
try {
    return await task;
} finally {
    if (sync.task === task) sync.task = null;
}
