// 3D Modeler — a native 3D modeler for Linux.
#include "ui/Icons.h"
#include "ui/MainWindow.h"
#include "ui/Theme.h"
#include <QApplication>
#include <QTimer>
#include <QFileInfo>
#include <QFile>
#include <QDir>
#include <QStandardPaths>
#include <QSurfaceFormat>

// The first start under this name (2.11): settings, materials and the crash-recovery copy kept
// under the old names are copied over (the old copies stay, so an older version still has them),
// and file-type defaults made for the old desktop id and file type move to the new ones.
static void copyTree(const QString& from, const QString& to) {
    QDir().mkpath(to);
    for (const QFileInfo& e : QDir(from).entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot)) {
        if (e.isDir())
            copyTree(e.filePath(), to + "/" + e.fileName());
        else
            QFile::copy(e.filePath(), to + "/" + e.fileName());
    }
}

static void moveDefaults(const QString& path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) return;
    const QString oldId = "folio-gable.desktop", newId = "org.bpss.Model.desktop";
    const QString oldType = "application/x-gable-model", newType = "application/x-bpss-model";
    QString text = QString::fromUtf8(f.readAll());
    f.close();
    if (!text.contains(oldId) && !text.contains(oldType)) return;
    QStringList out;
    for (QString line : text.split('\n')) {
        int eq = line.indexOf('=');
        if (eq > 0 && !line.trimmed().startsWith('#') && !line.trimmed().startsWith('[')) {
            QString key = line.left(eq) == oldType ? newType : line.left(eq);
            QStringList ids;
            for (QString id : line.mid(eq + 1).trimmed().split(';', Qt::SkipEmptyParts)) {
                if (id == oldId) id = newId;
                if (!ids.contains(id)) ids << id;
            }
            if (ids.isEmpty()) continue;
            line = key + "=" + ids.join(';') + ";";
        }
        out << line;
    }
    QFile o(path + ".bpss-new");
    if (o.open(QIODevice::WriteOnly)) {
        o.write(out.join('\n').toUtf8());
        o.close();
        QFile::remove(path);
        QFile::rename(path + ".bpss-new", path);
    }
}

static void migrateOldNames() {
    const QString cfg = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    const QString data = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
    const QString newCfg = cfg + "/bpss/bpss-model.conf";
    const QString newDir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    // newest old name first: before 2.11, then the pre-suite name
    const QString olds[] = {cfg + "/Folio/Folio Gable.conf", cfg + "/Gable/Gable.conf"};
    for (const QString& old : olds)
        if (QFile::exists(old) && !QFile::exists(newCfg)) {
            QDir().mkpath(QFileInfo(newCfg).absolutePath());
            QFile::copy(old, newCfg);
            break;
        }
    if (!QDir(newDir).exists()) {
        if (QDir(data + "/Folio/Folio Gable").exists())
            copyTree(data + "/Folio/Folio Gable", newDir);
        else if (QFile::exists(data + "/Gable/Gable/autosave.gbl")) {
            QDir().mkpath(newDir);
            QFile::copy(data + "/Gable/Gable/autosave.gbl", newDir + "/autosave.gbl");
        }
    }
    moveDefaults(cfg + "/mimeapps.list");
    moveDefaults(data + "/applications/mimeapps.list");
}

int main(int argc, char** argv) {
    QSurfaceFormat fmt;
    fmt.setVersion(3, 3);
    fmt.setProfile(QSurfaceFormat::CoreProfile);
    fmt.setDepthBufferSize(24);
    fmt.setStencilBufferSize(8);
    fmt.setSamples(4);
    QSurfaceFormat::setDefaultFormat(fmt);
    QApplication::setAttribute(Qt::AA_ShareOpenGLContexts);
    QApplication app(argc, argv);
    // the names Qt builds the settings and data folders from (~/.config/bpss/bpss-model.conf,
    // ~/.local/share/bpss/bpss-model). The window titles say "3D Modeler" themselves; a display
    // name would make Qt add it again to every dialog's title.
    QApplication::setApplicationName("bpss-model");
    QApplication::setOrganizationName("bpss");
    QApplication::setApplicationVersion(GABLE_VERSION);
    QApplication::setDesktopFileName("org.bpss.Model");
    migrateOldNames();
    // tests: start as if the desktop had a dark or loud colour theme (X2-01)
    if (qEnvironmentVariable("GABLE_DESKTOP_THEME") == "colour") {
        QPalette loud;
        for (auto r : {QPalette::Window, QPalette::Base, QPalette::Button, QPalette::AlternateBase, QPalette::ToolTipBase})
            loud.setColor(r, QColor(0x13, 0xd6, 0xc2));
        for (auto r : {QPalette::WindowText, QPalette::Text, QPalette::ButtonText, QPalette::ToolTipText, QPalette::PlaceholderText})
            loud.setColor(r, QColor(0xff, 0x2f, 0xd0));
        loud.setColor(QPalette::Highlight, QColor(0xd6, 0xff, 0x13));
        QApplication::setPalette(loud);
    } else if (qEnvironmentVariable("GABLE_DESKTOP_THEME") == "dark") {
        QPalette dk;
        for (auto r : {QPalette::Window, QPalette::Base, QPalette::Button, QPalette::AlternateBase})
            dk.setColor(r, QColor(0x24, 0x24, 0x24));
        for (auto r : {QPalette::WindowText, QPalette::Text, QPalette::ButtonText})
            dk.setColor(r, QColor(0xee, 0xee, 0xec));
        QApplication::setPalette(dk);
    }
    gable::theme::install(app);
    QApplication::setWindowIcon(QIcon(gable::appIconPixmap(256)));
    gable::MainWindow w;
    w.show();
    QStringList args = app.arguments();
    if (args.contains("--audit")) {
        QTimer::singleShot(400, &w, [&w] { QCoreApplication::exit(gable::runAudit(&w) ? 1 : 0); });
        return app.exec();
    }
    if (args.contains("--bench") || args.contains("--bench-check")) {
        QTimer::singleShot(400, &w, [&w] { QCoreApplication::exit(gable::runBench(&w)); });
        return app.exec();
    }
    if (args.size() > 1) w.openFile(args[1]);
    return app.exec();
}
