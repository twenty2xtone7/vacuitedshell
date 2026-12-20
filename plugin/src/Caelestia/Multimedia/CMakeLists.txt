pkg_check_modules(LibAV REQUIRED IMPORTED_TARGET libavformat libavcodec libavutil libswscale)

qml_module(caelestia-multimedia
    URI Caelestia.Multimedia
    SOURCES
        visualsource.cpp
        imagecache.cpp
        imagecacheworker.cpp
        ktxencoder.cpp
        videothumb.cpp
    QML_FILES
        Visual.qml
    LIBRARIES
        Qt::Quick
        Qt::Multimedia
        Qt::Concurrent
        Qt::Sql
        PkgConfig::LibAV
        rgbcx
)
