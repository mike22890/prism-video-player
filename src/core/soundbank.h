#pragma once
// 全局音效引擎 —— 任何交互都能喊它发声，音色跟着当前主题走。
// 每个主题目录下有四组 wav：tap / hover / nav / toggle。
// 每种音两个常驻 QSoundEffect（换主题时一次性装载），连点两下不互相打断；
// 不在播放时改 source —— setSource 会重新解码，第一次点有延迟。

#include <QObject>
#include <QUrl>
#include <QHash>
#include <QList>
#include <QElapsedTimer>

class QSoundEffect;

namespace volta {

class SoundBank : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString themeId READ themeId WRITE setThemeId NOTIFY themeIdChanged)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)

public:
    explicit SoundBank(QObject *parent = nullptr);
    ~SoundBank() override;

    QString themeId() const { return m_themeId; }
    void setThemeId(const QString &id);

    bool enabled() const { return m_enabled; }
    void setEnabled(bool v) { if (m_enabled != v) { m_enabled = v; emit enabledChanged(); } }

    // kind: tap / hover / nav / toggle（其它值静默忽略）
    Q_INVOKABLE void play(const QString &kind);

signals:
    void themeIdChanged();
    void enabledChanged();

private:
    void rebuildVoices();
    QString findThemesDir() const;

    QString m_themeId = QStringLiteral("terminal");
    bool m_enabled = true;
    QHash<QString, QList<QSoundEffect *>> m_voices; // kind -> 2 个常驻声部
    QHash<QString, qint64> m_last;     // kind -> 上次播放时刻（ms），节流
    QHash<QString, int> m_rr;          // kind -> 轮转索引
    QElapsedTimer m_clock;
};

} // namespace volta
