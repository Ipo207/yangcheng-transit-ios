import Foundation
import CoreLocation

/// 坐标转换：
/// - 地铁站点坐标来自高德地图公开地铁数据，本身就是 GCJ-02（与 Apple 地图中国大陆底图同源）；
/// - 出口坐标来自 OpenStreetMap（WGS-84），上地图 / 看街景前需要 WGS-84 → GCJ-02 纠偏；
/// - CoreLocation 拿到的用户定位是 WGS-84，与站点算距离前也要先转成 GCJ-02。
enum CoordTransform {
    static func outOfChina(lat: Double, lon: Double) -> Bool {
        lon < 72.004 || lon > 137.8347 || lat < 0.8293 || lat > 55.8271
    }

    private static func tLat(_ x: Double, _ y: Double) -> Double {
        var r = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        r += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        r += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        r += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return r
    }

    private static func tLon(_ x: Double, _ y: Double) -> Double {
        var r = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        r += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        r += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        r += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return r
    }

    /// WGS-84 → GCJ-02
    static func wgs2gcj(lat: Double, lon: Double) -> CLLocationCoordinate2D {
        if outOfChina(lat: lat, lon: lon) {
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        let a = 6378245.0
        let ee = 0.00669342162296594323
        var dLat = tLat(lon - 105.0, lat - 35.0)
        var dLon = tLon(lon - 105.0, lat - 35.0)
        let radLat = lat / 180.0 * .pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        dLat = (dLat * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * .pi)
        dLon = (dLon * 180.0) / (a / sqrtMagic * cos(radLat) * .pi)
        return CLLocationCoordinate2D(latitude: lat + dLat, longitude: lon + dLon)
    }

    static func wgs2gcj(_ c: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        wgs2gcj(lat: c.latitude, lon: c.longitude)
    }

    /// GCJ-02 → WGS-84（数值迭代反解，误差 < 1 米）
    static func gcj2wgs(lat: Double, lon: Double) -> CLLocationCoordinate2D {
        if outOfChina(lat: lat, lon: lon) {
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        var wLat = lat
        var wLon = lon
        for _ in 0..<4 {
            let g = wgs2gcj(lat: wLat, lon: wLon)
            wLat -= g.latitude - lat
            wLon -= g.longitude - lon
        }
        return CLLocationCoordinate2D(latitude: wLat, longitude: wLon)
    }

    static func gcj2wgs(_ c: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        gcj2wgs(lat: c.latitude, lon: c.longitude)
    }

    /// WGS-84 → 地图显示用 GCJ-02（出口坐标、用户定位纠偏用）
    static func display(_ c: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        wgs2gcj(c)
    }
}