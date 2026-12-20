#pragma once

#include <qimage.h>
#include <qnamespace.h>
#include <qsize.h>
#include <qstring.h>

namespace caelestia::shell::multimedia::videothumb {

// Pure software FFmpeg frame decode (never creates a hardware device context).
// Seeks to ~30% of duration and falls back to timestamp 0 if needed.
[[nodiscard]] QImage decodeFrame(const QString& path, const QSize& bucket, Qt::AspectRatioMode mode);

} // namespace caelestia::shell::multimedia::videothumb
