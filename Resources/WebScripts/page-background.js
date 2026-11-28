// 读取顶栏正下方实际可见的背景色：从页面顶部中点附近的元素向上查找第一个不透明背景，
// 找不到时回退 body / html。用于让抽屉顶栏与正文无缝衔接。
(() => {
    try {
        const clear = c => !c || c === 'transparent' || /^rgba\([^)]*,\s*0(\.0+)?\)$/.test(c);
        const pick = el => el ? getComputedStyle(el).backgroundColor : '';
        // 取顶部下方一点（避开页面边距），即顶栏下方真正可见的阅读区域。
        let el = document.elementFromPoint(Math.floor(window.innerWidth / 2), Math.min(24, window.innerHeight - 1));
        while (el && el !== document.documentElement) {
            const color = pick(el);
            if (!clear(color)) return color;
            el = el.parentElement;
        }
        let color = pick(document.body);
        if (clear(color)) color = pick(document.documentElement);
        return clear(color) ? '' : color;
    } catch (e) {
        return '';
    }
})()
