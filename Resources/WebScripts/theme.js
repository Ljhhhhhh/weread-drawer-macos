// 参数：targetDark (Boolean)。
// 微信读书只响应「可信」的真实点击，且其主题按钮在窄抽屉中位于视口之外，脚本 click() 无效。
// 因此这里只负责：判断当前主题；若需切换，把官方控制栏临时移入视口（几乎透明），
// 返回按钮中心坐标，由原生层发送真实鼠标点击；随后再调用 theme-restore.js 复原。
try {
    const isDark = !(document.body && document.body.classList.contains('wr_whiteTheme'));
    if (targetDark === isDark) return { state: 'unchanged' };

    const selector = targetDark
        ? ".readerControls_item.dark, .readerControls button.dark"
        : ".readerControls_item.white, .readerControls button.white";
    const button = document.querySelector(selector) ||
        document.querySelector('.readerControls_item.white, .readerControls_item.dark');
    const controls = button && button.closest('.readerControls');
    if (button && controls) {
        if (!('drawerSavedStyle' in controls.dataset)) {
            controls.dataset.drawerSavedStyle = controls.getAttribute('style') || '';
        }
        controls.style.cssText += ';position:fixed!important;right:4px!important;bottom:4px!important;left:auto!important;top:auto!important;' +
            'opacity:0.01!important;z-index:2147483647!important;pointer-events:auto!important;transform:none!important;';
        const rect = button.getBoundingClientRect();
        const x = rect.left + rect.width / 2;
        const y = rect.top + rect.height / 2;
        const hit = document.elementFromPoint(x, y);
        if (rect.width > 0 && hit && (hit === button || button.contains(hit))) {
            return { state: 'click', x, y };
        }
        controls.setAttribute('style', controls.dataset.drawerSavedStyle);
        delete controls.dataset.drawerSavedStyle;
    }

    // 非阅读页：尝试官方 Vuex Store（旧版页面）；新版页面不支持则返回 unsupported。
    const root = document.getElementById('app') || document.querySelector('.app') || document.body;
    const store = root && root.__vue__ && root.__vue__.$store;
    if (store && store.dispatch) {
        store.dispatch('toggleTheme', { isWhite: !targetDark, modifyCookie: true });
        return { state: 'store' };
    }
    return { state: 'unsupported' };
} catch (e) {
    return { state: 'error', message: String(e) };
}
