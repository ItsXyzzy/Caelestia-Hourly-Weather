import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.utils

Item {
    id: root

    // Ticks once a minute, so time-based text updates while the dashboard stays loaded.
    readonly property real nowMinute: Math.floor(Time.date.getTime() / 60000)
    readonly property int hourNow: Time.hours
    readonly property string dateKey: Time.format("yyyyMMdd")

    // The service drops hours that have already started and only refetches hourly,
    // so drop entries that have gone stale since the last fetch. An entry counts until
    // half past its hour.
    readonly property var allHourly: {
        const now = nowMinute * 60000;
        return (Weather.hourlyForecast ?? []).filter(h => parseTime(h.timestamp).getTime() >= now - 30 * 60000);
    }
    // The first entry is labelled "Now" when it starts within the next hour.
    readonly property bool firstIsNow: allHourly.length > 0 && parseTime(allHourly[0].timestamp).getTime() - nowMinute * 60000 < 60 * 60000

    // The card shows a window onto allHourly. The arrows move hourOffset
    // and scrollPos glides after it, so the whole strip scrolls as one piece.
    readonly property int windowSize: 12
    readonly property int step: 6
    readonly property int rainHours: 3
    readonly property int maxOffset: Math.max(0, allHourly.length - windowSize)

    property int hourOffset: 0
    property real scrollPos: hourOffset
    // true starts with the hourly forecast collapsed
    readonly property bool startCollapsed: false

    property bool hourlyExpanded: !startCollapsed

    onMaxOffsetChanged: {
        if (hourOffset > maxOffset)
            hourOffset = maxOffset;
    }

    Behavior on scrollPos {
        Anim {
            type: Anim.EmphasizedLarge
        }
    }

    function parseTime(ts: string): var {
        return new Date(ts.replace("T", " ").replace(/-/g, "/"));
    }

    // Imperial when the resolved temperature unit is Fahrenheit (this also covers Auto).
    function useImperial(): bool {
        return Math.round(Units.toTemperature(0, GlobalConfig.services.weatherUnits)) === 32;
    }

    function windValue(): string {
        if (!Weather.cc)
            return "--";
        if (useImperial())
            return Tr.tr("%1 mph").arg(Math.round(Weather.windSpeed * 0.621371));
        return Tr.tr("%1 km/h").arg(Math.round(Weather.windSpeed));
    }

    function humidityNote(): string {
        if (!Weather.cc)
            return "";
        const h = Weather.humidity;
        if (h < 30)
            return Tr.tr("Dry");
        if (h < 60)
            return Tr.tr("Comfortable");
        if (h < 80)
            return Tr.tr("Humid");
        return Tr.tr("Very humid");
    }

    // How far the temperature feels from the real one, in the units on display.
    function feelsLikeNote(): string {
        if (!Weather.cc)
            return "";
        const unit = GlobalConfig.services.weatherUnits;
        const shown = t => Math.round(Units.toTemperature(t, unit));
        const d = shown(Weather.cc.feelsLikeC) - shown(Weather.cc.tempC);
        if (d === 0)
            return Tr.tr("Same as the air");
        return (d < 0 ? Tr.tr("%1° colder") : Tr.tr("%1° warmer")).arg(Math.abs(d));
    }

    // Beaufort scale, from the wind speed in km/h.
    function windNote(): string {
        if (!Weather.cc)
            return "";
        const names = [Tr.tr("Calm"), Tr.tr("Light air"), Tr.tr("Light breeze"), Tr.tr("Gentle breeze"), Tr.tr("Moderate breeze"), Tr.tr("Fresh breeze"), Tr.tr("Strong breeze"), Tr.tr("Near gale"), Tr.tr("Gale"), Tr.tr("Strong gale"), Tr.tr("Storm"), Tr.tr("Violent storm"), Tr.tr("Hurricane force")];
        const limits = [1, 5, 11, 19, 28, 38, 49, 61, 74, 88, 102, 117];
        const v = Math.round(Weather.windSpeed);
        const i = limits.findIndex(l => v <= l);
        return names[i < 0 ? names.length - 1 : i];
    }

    // Highest rain chance over the next few hours.
    function rainChance(): int {
        const hours = allHourly.slice(0, rainHours);
        return hours.reduce((m, h) => Math.max(m, h.precipChance), 0);
    }

    // One sentence for the day, built from data we already fetch.
    function summary(): string {
        const today = Weather.forecast && Weather.forecast.length > 0 ? Weather.forecast[0] : null;
        const hours = allHourly.slice(0, 12);
        if (!Weather.cc || !today || hours.length === 0)
            return "";

        const snowCodes = [71, 73, 75, 77, 85, 86];
        const wetCodes = [51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82, 95, 96, 99].concat(snowCodes);
        const timeOf = h => Qt.formatDateTime(parseTime(h.timestamp), Units.twelveHourClock ? "h A" : "HH:mm");

        const parts = [Tr.tr("%1 now").arg(Weather.description)];

        if (wetCodes.includes(Weather.cc.weatherCode)) {
            const dry = hours.slice(1).find(h => h.precipChance < 30);
            parts.push(dry ? Tr.tr("easing around %1").arg(timeOf(dry)) : Tr.tr("staying wet for hours"));
        } else {
            const wet = hours.find(h => h.precipChance >= 50);
            if (wet)
                parts.push((snowCodes.includes(wet.weatherCode) ? Tr.tr("snow from %1") : Tr.tr("rain from %1")).arg(timeOf(wet)));
            else
                parts.push(Tr.tr("staying dry"));
        }

        if (hourNow < 17)
            parts.push(Tr.tr("high of %1").arg(Weather.formatTemp(today.maxTempC, true)));
        else
            parts.push(Tr.tr("down to %1 overnight").arg(Weather.formatTemp(Math.min(...hours.map(h => h.tempC)), true)));

        return parts.join(", ") + ".";
    }

    implicitWidth: Math.max(840, layout.implicitWidth)
    implicitHeight: layout.implicitHeight
    Component.onCompleted: Weather.reload()

    ColumnLayout {
        id: layout

        anchors.fill: parent
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.leftMargin: Tokens.padding.large
            Layout.rightMargin: Tokens.padding.large
            Layout.fillWidth: true

            Column {
                spacing: Tokens.spacing.extraSmall

                StyledText {
                    text: Weather.city || Tr.tr("Loading...")
                    font: Tokens.font.body.builders.large.size(28).weight(Font.DemiBold).build()
                    color: Colours.palette.m3onSurface
                }

                StyledText {
                    text: {
                        root.dateKey;
                        return new Date().toLocaleDateString(Qt.locale(), "dddd, MMMM d");
                    }
                    font: Tokens.font.body.small
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            Item {
                Layout.fillWidth: true
            }

            Row {
                spacing: Tokens.spacing.largeIncreased

                WeatherStat {
                    icon: "wb_twilight"
                    label: Tr.tr("Sunrise")
                    value: Weather.sunrise
                    colour: Colours.palette.m3tertiary
                }

                WeatherStat {
                    icon: "bedtime"
                    label: Tr.tr("Sunset")
                    value: Weather.sunset
                    colour: Colours.palette.m3tertiary
                }
            }
        }

        StyledRect {
            Layout.fillWidth: true
            implicitHeight: bigInfoRow.implicitHeight + Tokens.padding.small

            radius: Tokens.rounding.extraLarge * 2
            color: Colours.tPalette.m3surfaceContainer

            RowLayout {
                id: bigInfoRow

                anchors.centerIn: parent
                spacing: Tokens.spacing.largeIncreased

                MaterialIcon {
                    Layout.alignment: Qt.AlignVCenter
                    text: Weather.icon
                    fontStyle: Tokens.font.icon.builders.extraLarge.scale(3).build()
                    color: Colours.palette.m3secondary
                    animate: true
                }

                ColumnLayout {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: -Tokens.spacing.small

                    StyledText {
                        text: Weather.temp
                        font: Tokens.font.body.builders.large.size(28 * 2).weight(Font.Medium).build()
                        color: Colours.palette.m3primary
                    }

                    StyledText {
                        Layout.leftMargin: Tokens.padding.extraSmall
                        text: Weather.description
                        font: Tokens.font.body.medium
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.large
            Layout.rightMargin: Tokens.padding.large
            visible: text.length > 0
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: root.summary()
            font: Tokens.font.body.medium
            color: Colours.palette.m3onSurfaceVariant
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            DetailCard {
                icon: "umbrella"
                label: Tr.tr("Rain chance")
                value: root.allHourly.length > 0 ? Strings.percent(root.rainChance()) : "--"
                note: Tr.tr("Next %1 hours").arg(root.rainHours)
                colour: Colours.palette.m3primary
            }
            DetailCard {
                icon: "water_drop"
                label: Tr.tr("Humidity")
                value: Weather.cc ? Strings.percent(Weather.humidity) : "--"
                note: root.humidityNote()
                colour: Colours.palette.m3secondary
            }
            DetailCard {
                icon: "thermostat"
                label: Tr.trCtx("Feels like", "apparent temperature")
                value: Weather.feelsLike
                note: root.feelsLikeNote()
                colour: Colours.palette.m3primary
            }
            DetailCard {
                icon: "air"
                label: Tr.tr("Wind")
                value: root.windValue()
                note: root.windNote()
                colour: Colours.palette.m3tertiary
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            Layout.leftMargin: Tokens.padding.medium
            Layout.rightMargin: Tokens.padding.medium
            visible: root.allHourly.length > 0
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("Hourly forecast")
                font: Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
                color: Colours.palette.m3onSurface
            }

            IconButton {
                icon: "chevron_left"
                shown: root.hourlyExpanded
                active: root.hourOffset > 0
                onClicked: root.hourOffset = Math.max(0, root.hourOffset - root.step)
            }

            IconButton {
                icon: "chevron_right"
                shown: root.hourlyExpanded
                active: root.hourOffset < root.maxOffset
                onClicked: root.hourOffset = Math.min(root.maxOffset, root.hourOffset + root.step)
            }

            IconButton {
                icon: root.hourlyExpanded ? "expand_less" : "expand_more"
                onClicked: root.hourlyExpanded = !root.hourlyExpanded
            }
        }

        StyledClippingRect {
            id: hourlyCard

            Layout.fillWidth: true
            // Leaves the layout once fully closed, so it doesn't add an empty gap.
            visible: root.allHourly.length > 0 && (root.hourlyExpanded || height > 0)
            implicitHeight: root.hourlyExpanded ? hourStrip.implicitHeight + Tokens.padding.medium * 2 : 0

            radius: Math.min(Tokens.rounding.large, height / 2)
            color: Colours.tPalette.m3surfaceContainer
            opacity: Math.min(1, height / 12)

            Behavior on implicitHeight {
                Anim {
                    type: Anim.EmphasizedLarge
                }
            }

            // Not anchored to the bottom, so collapsing clips the strip instead of squashing it.
            HourStrip {
                id: hourStrip

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Tokens.padding.medium
                opacity: root.hourlyExpanded ? 1 : 0
                entries: root.allHourly
                scrollPos: root.scrollPos
                restPos: root.hourOffset
                nowIndex: root.firstIsNow ? 0 : -1
                windowSize: root.windowSize

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }
        }

        StyledText {
            Layout.topMargin: Tokens.spacing.medium
            Layout.leftMargin: Tokens.padding.medium
            visible: forecastRepeater.count > 0
            text: Tr.tr("7-day forecast")
            font: Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
            color: Colours.palette.m3onSurface
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            Repeater {
                id: forecastRepeater

                model: Weather.forecast

                StyledRect {
                    id: forecastItem

                    required property int index
                    required property var modelData

                    Layout.fillWidth: true
                    implicitHeight: forecastItemColumn.implicitHeight + Tokens.padding.medium * 2

                    radius: Tokens.rounding.large
                    color: Colours.tPalette.m3surfaceContainer

                    ColumnLayout {
                        id: forecastItemColumn

                        anchors.centerIn: parent
                        spacing: Tokens.spacing.small

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: forecastItem.index === 0 ? Tr.trCtx("Today", "forecast column") : new Date(forecastItem.modelData.date).toLocaleDateString(Qt.locale(), "ddd")
                            font: Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
                            color: Colours.palette.m3primary
                        }

                        StyledText {
                            Layout.topMargin: -Tokens.spacing.extraSmall
                            Layout.alignment: Qt.AlignHCenter
                            text: new Date(forecastItem.modelData.date).toLocaleDateString(Qt.locale(), "MMM d")
                            font: Tokens.font.body.small
                            opacity: 0.7
                            color: Colours.palette.m3onSurfaceVariant
                        }

                        MaterialIcon {
                            Layout.alignment: Qt.AlignHCenter
                            text: forecastItem.modelData.icon
                            fontStyle: Tokens.font.icon.extraLarge
                            color: Colours.palette.m3secondary
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: {
                                const min = Weather.formatTemp(forecastItem.modelData.minTempC, true);
                                const max = Weather.formatTemp(forecastItem.modelData.maxTempC, true);
                                return Tr.trCtx("%1 / %2", "min/max temperature").arg(min).arg(max);
                            }
                            font: Tokens.font.body.builders.small.weight(Font.DemiBold).build()
                            color: Colours.palette.m3tertiary
                        }
                    }
                }
            }
        }
    }

    // Every hour as one continuous strip. Only columns near the viewport are built.
    component HourStrip: ColumnLayout {
        id: strip

        required property var entries
        required property real scrollPos
        required property int restPos
        required property int nowIndex
        required property int windowSize

        readonly property real colW: chart.width / windowSize
        readonly property int firstIdx: Math.max(0, Math.floor(scrollPos) - 1)
        readonly property int slotCount: Math.max(0, Math.min(windowSize + 3, entries.length - firstIdx))

        // Temperature range of the page the strip is scrolling to. Uses restPos rather
        // than scrollPos so the highlighted dots don't change size mid-scroll.
        readonly property var visibleRange: {
            const n = entries.length;
            if (n === 0)
                return {
                    lo: 0,
                    hi: 0
                };
            const a = Math.max(0, Math.min(n - 1, restPos));
            const b = Math.max(0, Math.min(n - 1, restPos + windowSize - 1));
            let lo = Infinity;
            let hi = -Infinity;
            for (let i = a; i <= b; i++) {
                lo = Math.min(lo, entries[i].tempC);
                hi = Math.max(hi, entries[i].tempC);
            }
            return lo <= hi ? {
                lo: lo,
                hi: hi
            } : {
                lo: 0,
                hi: 0
            };
        }

        // The scale looks at a few pages around the view rather than only the page on screen,
        // so it shifts gradually instead of re-fitting every time the window moves.
        readonly property int scaleSpan: 3
        readonly property var scaleRange: {
            const n = entries.length;
            if (n === 0)
                return {
                    lo: 0,
                    hi: 0
                };
            const pagesBefore = Math.floor((scaleSpan - 1) / 2);
            const a = Math.max(0, Math.min(n - 1, Math.floor(scrollPos) - pagesBefore * windowSize));
            const b = Math.max(0, Math.min(n - 1, Math.ceil(scrollPos) + (scaleSpan - pagesBefore) * windowSize - 1));
            let lo = Infinity;
            let hi = -Infinity;
            for (let i = a; i <= b; i++) {
                lo = Math.min(lo, entries[i].tempC);
                hi = Math.max(hi, entries[i].tempC);
            }
            return lo <= hi ? {
                lo: lo,
                hi: hi
            } : {
                lo: 0,
                hi: 0
            };
        }

        // The chart eases toward that range so the scale glides.
        property real viewMin: scaleRange.lo
        property real viewMax: scaleRange.hi

        function xAt(i: int): real {
            return colW * (i + 0.5);
        }

        function yAt(temp: real): real {
            const range = viewMax - viewMin;
            const t = range > 0 ? (temp - viewMin) / range : 0.5;
            return chart.padTop + chart.plotH * (1 - t);
        }

        function formatHour(h: int): string {
            if (Units.twelveHourClock) {
                const suffix = h >= 12 ? "PM" : "AM";
                const hr = h % 12 === 0 ? 12 : h % 12;
                return `${hr}${suffix}`;
            }
            return `${String(h).padStart(2, "0")}:00`;
        }

        // Midnight shows the weekday instead of 00:00.
        function hourLabel(entry: var): string {
            if (entry.hour === 0) {
                const d = new Date(entry.timestamp.replace("T", " ").replace(/-/g, "/"));
                return d.toLocaleDateString(Qt.locale(), "ddd");
            }
            return formatHour(entry.hour);
        }

        spacing: 0

        Behavior on viewMin {
            Anim {
                type: Anim.SlowEffects
            }
        }

        Behavior on viewMax {
            Anim {
                type: Anim.SlowEffects
            }
        }

        Item {
            id: chart

            readonly property real padTop: 26
            readonly property real padBottom: 12
            readonly property real plotH: height - padTop - padBottom

            // Smooth curve: cubic segments with horizontal handles.
            readonly property string curvePath: {
                const n = strip.slotCount;
                if (n < 2)
                    return "";
                const first = strip.firstIdx;
                let d = `M ${strip.xAt(first)} ${strip.yAt(strip.entries[first].tempC)}`;
                for (let i = first + 1; i < first + n; i++) {
                    const x0 = strip.xAt(i - 1);
                    const y0 = strip.yAt(strip.entries[i - 1].tempC);
                    const x1 = strip.xAt(i);
                    const y1 = strip.yAt(strip.entries[i].tempC);
                    const cx = (x0 + x1) / 2;
                    d += ` C ${cx} ${y0}, ${cx} ${y1}, ${x1} ${y1}`;
                }
                return d;
            }
            readonly property real firstX: strip.xAt(strip.firstIdx)
            readonly property real lastX: strip.xAt(strip.firstIdx + strip.slotCount - 1)

            Layout.fillWidth: true
            Layout.preferredHeight: 120

            Item {
                id: chartContent

                x: -strip.scrollPos * strip.colW
                width: strip.entries.length * strip.colW
                height: chart.height

                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        strokeWidth: 0
                        fillGradient: LinearGradient {
                            x1: 0
                            y1: 0
                            x2: 0
                            y2: chart.height

                            GradientStop {
                                position: 0
                                color: Qt.alpha(Colours.palette.m3primary, 0.28)
                            }
                            GradientStop {
                                position: 1
                                color: Qt.alpha(Colours.palette.m3primary, 0)
                            }
                        }

                        PathSvg {
                            path: chart.curvePath ? `${chart.curvePath} L ${chart.lastX} ${chart.height} L ${chart.firstX} ${chart.height} Z` : ""
                        }
                    }
                }

                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        strokeWidth: 3
                        strokeColor: Colours.palette.m3primary
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin

                        PathSvg {
                            path: chart.curvePath
                        }
                    }
                }

                Repeater {
                    model: strip.slotCount

                    Item {
                        id: dot

                        required property int index

                        readonly property int dataIndex: strip.firstIdx + index
                        readonly property var entry: strip.entries[dataIndex]
                        readonly property bool isNow: dataIndex === strip.nowIndex
                        readonly property bool isExtreme: (entry?.tempC ?? 0) === strip.visibleRange.hi || (entry?.tempC ?? 0) === strip.visibleRange.lo

                        visible: entry !== undefined
                        x: strip.xAt(dataIndex)
                        y: strip.yAt(entry?.tempC ?? 0)

                        StyledRect {
                            anchors.centerIn: parent
                            implicitWidth: dot.isExtreme ? 12 : 8
                            implicitHeight: implicitWidth
                            radius: Tokens.rounding.full
                            color: dot.isNow ? Colours.palette.m3tertiary : Colours.palette.m3primary
                        }

                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: -height - 8
                            text: Weather.formatTemp(dot.entry?.tempC, true)
                            font: Tokens.font.body.builders.small.weight(Font.DemiBold).build()
                            color: dot.isNow ? Colours.palette.m3tertiary : Colours.palette.m3onSurface
                        }
                    }
                }
            }
        }

        // Columns use strip.xAt so they line up with the dots.
        Item {
            id: hourRow

            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            implicitHeight: sizer.implicitHeight

            // Never shown. Gives the row the height of a real cell.
            HourCell {
                id: sizer

                opacity: 0
                enabled: false
                label: "00:00"
                icon: "cloud"
                precip: 100
            }

            Item {
                x: -strip.scrollPos * strip.colW

                Repeater {
                    model: strip.slotCount

                    HourCell {
                        id: cell

                        required property int index

                        readonly property int dataIndex: strip.firstIdx + index
                        readonly property var entry: strip.entries[dataIndex]
                        readonly property bool isNow: dataIndex === strip.nowIndex

                        x: strip.xAt(dataIndex) - width / 2
                        width: strip.colW

                        now: isNow
                        midnight: (entry?.hour ?? -1) === 0 && !isNow
                        label: isNow ? Tr.trCtx("Now", "hourly forecast, current hour") : (entry ? strip.hourLabel(entry) : "")
                        icon: entry?.icon ?? ""
                        precip: entry?.precipChance ?? 0
                    }
                }
            }
        }
    }

    component HourCell: ColumnLayout {
        id: cell

        property string label
        property string icon
        property int precip
        property bool now
        property bool midnight

        spacing: Tokens.spacing.extraSmall

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: cell.label
            font: Tokens.font.body.builders.small.weight(cell.now || cell.midnight ? Font.DemiBold : Font.Normal).build()
            color: cell.now ? Colours.palette.m3tertiary : (cell.midnight ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant)
        }

        MaterialIcon {
            Layout.alignment: Qt.AlignHCenter
            text: cell.icon
            fontStyle: Tokens.font.icon.large
            color: Colours.palette.m3secondary
        }

        // Hidden under 20%, but keeps its space so columns don't shift.
        StyledRect {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: rainLabel.implicitWidth + Tokens.padding.small * 2
            implicitHeight: rainLabel.implicitHeight + Tokens.padding.extraSmall * 2
            radius: Tokens.rounding.full
            color: Qt.alpha(Colours.palette.m3secondary, 0.1 + 0.3 * (cell.precip / 100))
            opacity: cell.precip >= 20 ? 1 : 0

            StyledText {
                id: rainLabel

                anchors.centerIn: parent
                text: Strings.percent(cell.precip)
                font: Tokens.font.body.builders.small.weight(Font.DemiBold).build()
                color: Colours.palette.m3secondary
            }
        }
    }

    component IconButton: StyledRect {
        id: arrow

        required property string icon
        property bool active: true
        property bool shown: true

        signal clicked

        implicitWidth: 36
        implicitHeight: 36
        radius: Tokens.rounding.full
        color: Colours.tPalette.m3surfaceContainerHigh
        opacity: shown ? (active ? 1 : 0.38) : 0

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        StateLayer {
            radius: Tokens.rounding.full
            disabled: !arrow.active || !arrow.shown
            color: Colours.palette.m3onSurface
            onClicked: arrow.clicked()
        }

        MaterialIcon {
            anchors.centerIn: parent
            text: arrow.icon
            color: Colours.palette.m3onSurface
            fontStyle: Tokens.font.icon.medium
        }
    }

    component DetailCard: StyledRect {
        id: detailRoot

        property string icon
        property string label
        property string value
        property string note
        property color colour

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.preferredHeight: Math.max(60, content.implicitHeight + Tokens.padding.medium * 2)
        radius: Tokens.rounding.medium
        color: Colours.tPalette.m3surfaceContainer

        Row {
            id: content

            anchors.centerIn: parent
            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: detailRoot.icon
                color: detailRoot.colour
                fontStyle: Tokens.font.icon.large
                anchors.verticalCenter: parent.verticalCenter
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                StyledText {
                    text: detailRoot.label
                    font: Tokens.font.body.small
                    opacity: 0.7
                    horizontalAlignment: Text.AlignLeft
                }
                StyledText {
                    text: detailRoot.value
                    font: Tokens.font.body.builders.small.weight(Font.DemiBold).build()
                    horizontalAlignment: Text.AlignLeft
                }
                StyledText {
                    visible: detailRoot.note.length > 0
                    text: detailRoot.note
                    font: Tokens.font.label.small
                    opacity: 0.55
                    horizontalAlignment: Text.AlignLeft
                }
            }
        }
    }

    component WeatherStat: Row {
        id: weatherStat

        property string icon
        property string label
        property string value
        property color colour

        spacing: Tokens.spacing.small

        MaterialIcon {
            text: weatherStat.icon
            fontStyle: Tokens.font.icon.extraLarge
            color: weatherStat.colour
        }

        Column {
            StyledText {
                text: weatherStat.label
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }
            StyledText {
                text: weatherStat.value
                font: Tokens.font.body.builders.small.weight(Font.DemiBold).build()
                color: Colours.palette.m3onSurface
            }
        }
    }
}
