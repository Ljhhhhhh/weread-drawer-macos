// 主题点击后调用：复原 theme.js 临时移动的官方控制栏，并强制一次样式重算。
// 微信读书原地切换主题后，WebKit 不会重新应用阅读区背景等规则（文字变了、背景仍是旧主题），
// 同一任务内短暂 display:none 再恢复可触发完整重算（不会绘制中间帧），效果与刷新页面一致。
// 返回当前是否为暗色；出错时返回 null。
(() => {
    try {
        const controls = document.querySelector('.readerControls[data-drawer-saved-style]');
        if (controls) {
            controls.setAttribute('style', controls.dataset.drawerSavedStyle || '');
            delete controls.dataset.drawerSavedStyle;
        }
        const body = document.body;
        if (body) {
            const x = window.scrollX;
            const y = window.scrollY;
            const display = body.style.getPropertyValue('display');
            const priority = body.style.getPropertyPriority('display');
            body.style.setProperty('display', 'none', 'important');
            void body.offsetHeight;
            if (display) {
                body.style.setProperty('display', display, priority);
            } else {
                body.style.removeProperty('display');
            }
            void body.offsetHeight;
            if (window.scrollX !== x || window.scrollY !== y) window.scrollTo(x, y);
        }
        return !(body && body.classList.contains('wr_whiteTheme'));
    } catch (e) {
        return null;
    }
})()
