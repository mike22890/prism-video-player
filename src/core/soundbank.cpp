#include "core/soundbank.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QSoundEffect>
#include <QUrl>

namespace volta {

SoundBank::SoundBank(QObject *parent)
    : QObject(parent)
{
    m_clock.start();
    rebuildVoices();
}

SoundBank::~SoundBank() = default;

QString SoundBank::findThemesDir() const
{
    const QStringList roots = {
        QDir::current().absoluteFilePath(QStringLiteral("themes")),
        QDir::current().absoluteFilePath(QStringLiteral("../themes")),
        QDir(QCoreApplication::applicationDirPath()).absoluteFilePath(QStringLiteral("themes")),
        QDir(QCoreApplication::applicationDirPath()).absoluteFilePath(QStringLiteral("../../themes"))
    };
    for (const QString &r : roots)
        if (QDir(r).exists())
            return r;
    return QString();
}

void SoundBank::rebuildVoices()
{
    // 换主题：旧声部整体作废，按新主题的 wav 重新装一遍（每种 2 声部）。
    for (const QList<QSoundEffect *> &pair : m_voices)
        qDeleteAll(pair);
    m_voices.clear();
    m_rr.clear();

    const QString dir = findThemesDir();
    if (dir.isEmpty() || m_themeId.isEmpty())
        return;

    static const char *kinds[] = { "tap", "hover", "nav", "toggle" };
    int loaded = 0;
    for (const char *k : kinds) {
        const QString p = QDir(dir).absoluteFilePath(m_themeId + QStringLiteral("/") + k + QStringLiteral(".wav"));
        if (!QFile::exists(p))
            continue;
        const QUrl url = QUrl::fromLocalFile(p);
        QList<QSoundEffect *> pair;
        for (int i = 0; i < 2; ++i) {
            auto *e = new QSoundEffect(this);
            e->setVolume(0.65);   // 新音源峰值−6dB，0.35 会压到几乎听不见
            e->setSource(url);
            pair.append(e);
        }
        m_voices.insert(QString::fromLatin1(k), pair);
        ++loaded;
    }
    qInfo("[VOLTA] Sfx theme=%s kinds=%d", qPrintable(m_themeId), loaded);
}

void SoundBank::setThemeId(const QString &id)
{
    if (m_themeId == id)
        return;
    m_themeId = id;
    rebuildVoices();
    emit themeIdChanged();
}

void SoundBank::play(const QString &kind)
{
    if (!m_enabled)
        return;
    const auto it = m_voices.constFind(kind);
    if (it == m_voices.constEnd() || it.value().isEmpty())
        return;

    // hover 节流：鼠标划过一排列表项时别像机关枪
    const qint64 now = m_clock.elapsed();
    const qint64 gap = (kind == QStringLiteral("hover")) ? 70 : 0;
    if (now - m_last.value(kind, -9999) < gap)
        return;
    m_last.insert(kind, now);

    const QList<QSoundEffect *> &pair = it.value();
    int idx = m_rr.value(kind, 0) % pair.size();
    m_rr.insert(kind, idx + 1);
    QSoundEffect *e = pair.at(idx);
    if (e->status() == QSoundEffect::Error)   // 坏文件换另一声部，别静默吞掉所有音
        e = pair.at((idx + 1) % pair.size());
    e->play();
}

} // namespace volta
