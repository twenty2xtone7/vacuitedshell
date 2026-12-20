#include "videothumb.hpp"

#include <qloggingcategory.h>
#include <qtransform.h>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/display.h>
#include <libavutil/error.h>
#include <libswscale/swscale.h>
}

#include <cmath>
#include <cstdint>
#include <memory>

#include "ktxencoder.hpp"

namespace {

Q_LOGGING_CATEGORY(lcVideoThumb, "caelestia.multimedia.video.thumb", QtInfoMsg)

constexpr int k_maxPacketsPerAttempt = 512;

struct FormatContextDeleter {
    void operator()(AVFormatContext* ctx) const { avformat_close_input(&ctx); }
};

struct CodecContextDeleter {
    void operator()(AVCodecContext* ctx) const { avcodec_free_context(&ctx); }
};

struct PacketDeleter {
    void operator()(AVPacket* packet) const { av_packet_free(&packet); }
};

struct FrameDeleter {
    void operator()(AVFrame* frame) const { av_frame_free(&frame); }
};

struct SwsContextDeleter {
    void operator()(SwsContext* ctx) const { sws_freeContext(ctx); }
};

QString avError(int code) {
    char buffer[AV_ERROR_MAX_STRING_SIZE]{};
    av_strerror(code, buffer, sizeof(buffer));
    return QString::fromUtf8(buffer);
}

int displayRotationDegrees(const AVStream* stream) {
    if (!stream || !stream->codecpar)
        return 0;

    const auto* sd = av_packet_side_data_get(
        stream->codecpar->coded_side_data, stream->codecpar->nb_coded_side_data, AV_PKT_DATA_DISPLAYMATRIX);
    if (!sd || !sd->data || sd->size < 9 * static_cast<int>(sizeof(int32_t)))
        return 0;

    const double raw = av_display_rotation_get(reinterpret_cast<const int32_t*>(sd->data));
    if (!std::isfinite(raw))
        return 0;

    int deg = static_cast<int>(std::lround(-raw)) % 360;
    if (deg < 0)
        deg += 360;
    return deg;
}

const AVFrame* decodeFirstFrame(AVFormatContext* format, AVCodecContext* codec, int streamIndex, AVPacket* packet,
    AVFrame* frame, int64_t seekTimestamp, bool doSeek) {
    if (doSeek) {
        if (av_seek_frame(format, streamIndex, seekTimestamp, AVSEEK_FLAG_BACKWARD) < 0)
            return nullptr;
        avcodec_flush_buffers(codec);
    }

    int packetsRead = 0;
    while (packetsRead < k_maxPacketsPerAttempt) {
        const int read = av_read_frame(format, packet);
        if (read < 0 && read != AVERROR_EOF)
            return nullptr;

        AVPacket* pkt = read >= 0 ? packet : nullptr;
        if (pkt && pkt->stream_index != streamIndex) {
            av_packet_unref(pkt);
            ++packetsRead;
            continue;
        }

        if (pkt)
            ++packetsRead;

        const int sent = avcodec_send_packet(codec, pkt);
        if (pkt)
            av_packet_unref(pkt);
        if (sent < 0 && sent != AVERROR_EOF)
            return nullptr;

        if (avcodec_receive_frame(codec, frame) >= 0)
            return frame;

        if (!pkt)
            return nullptr;
    }

    return nullptr;
}

} // namespace

namespace caelestia::shell::multimedia::videothumb {

QImage decodeFrame(const QString& path, const QSize& bucket, Qt::AspectRatioMode mode) {
    AVFormatContext* rawFormat = nullptr;
    const QByteArray localPath = path.toLocal8Bit();
    if (const int err = avformat_open_input(&rawFormat, localPath.constData(), nullptr, nullptr); err < 0) {
        qCWarning(lcVideoThumb).noquote() << "Failed to open video" << path << avError(err);
        return {};
    }
    std::unique_ptr<AVFormatContext, FormatContextDeleter> format(rawFormat);

    if (const int err = avformat_find_stream_info(format.get(), nullptr); err < 0) {
        qCWarning(lcVideoThumb).noquote() << "Failed to read stream info" << path << avError(err);
        return {};
    }

    const AVCodec* decoder = nullptr;
    const int streamIndex = av_find_best_stream(format.get(), AVMEDIA_TYPE_VIDEO, -1, -1, &decoder, 0);
    if (streamIndex < 0 || !decoder) {
        qCWarning(lcVideoThumb).noquote() << "No video stream in" << path << avError(streamIndex);
        return {};
    }

    AVStream* stream = format->streams[streamIndex];
    std::unique_ptr<AVCodecContext, CodecContextDeleter> codec(avcodec_alloc_context3(decoder));
    if (!codec || avcodec_parameters_to_context(codec.get(), stream->codecpar) < 0) {
        qCWarning(lcVideoThumb).noquote() << "Failed to configure decoder for" << path;
        return {};
    }
    codec->thread_count = 0;

    if (const int err = avcodec_open2(codec.get(), decoder, nullptr); err < 0) {
        qCWarning(lcVideoThumb).noquote() << "Failed to open decoder for" << path << avError(err);
        return {};
    }

    std::unique_ptr<AVPacket, PacketDeleter> packet(av_packet_alloc());
    std::unique_ptr<AVFrame, FrameDeleter> frame(av_frame_alloc());
    if (!packet || !frame)
        return {};

    const AVFrame* decoded = nullptr;
    if (format->duration > 0 && format->duration != AV_NOPTS_VALUE) {
        const int64_t thirtyPctUs = format->duration * 3 / 10;
        const int64_t seekTs = av_rescale_q(thirtyPctUs, AV_TIME_BASE_Q, stream->time_base);
        decoded = decodeFirstFrame(format.get(), codec.get(), streamIndex, packet.get(), frame.get(), seekTs, true);
    }

    if (!decoded) {
        av_frame_unref(frame.get());
        decoded = decodeFirstFrame(format.get(), codec.get(), streamIndex, packet.get(), frame.get(), 0, true);
    }

    if (!decoded || decoded->width <= 0 || decoded->height <= 0 || decoded->format == AV_PIX_FMT_NONE)
        return {};

    const int rotation = displayRotationDegrees(stream);
    const bool swapped = rotation == 90 || rotation == 270;

    const QSize native(decoded->width, decoded->height);
    const QSize orientedNative = swapped ? native.transposed() : native;
    QSize orientedTarget = orientedNative;
    if (bucket.isValid() && !bucket.isEmpty()) {
        const auto fit = ktx::fitFor(orientedNative, bucket, mode);
        if (fit.scaled.isValid() && !fit.scaled.isEmpty())
            orientedTarget = fit.scaled;
    }

    const QSize scaleTarget = swapped ? orientedTarget.transposed() : orientedTarget;
    std::unique_ptr<SwsContext, SwsContextDeleter> scaler(
        sws_getContext(decoded->width, decoded->height, static_cast<AVPixelFormat>(decoded->format),
            scaleTarget.width(), scaleTarget.height(), AV_PIX_FMT_BGRA, SWS_BILINEAR, nullptr, nullptr, nullptr));
    if (!scaler)
        return {};

    QImage image(scaleTarget, QImage::Format_ARGB32);
    if (image.isNull())
        return {};

    std::uint8_t* dsts[] = { image.bits() };
    const int strides[] = { static_cast<int>(image.bytesPerLine()) };
    sws_scale(scaler.get(), decoded->data, decoded->linesize, 0, decoded->height, dsts, strides);

    if (rotation == 90 || rotation == 180 || rotation == 270) {
        QTransform transform;
        transform.rotate(rotation);
        image = image.transformed(transform, Qt::SmoothTransformation);
    }

    return image;
}

} // namespace caelestia::shell::multimedia::videothumb
