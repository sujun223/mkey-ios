import SwiftUI
import MapKit
import UIKit

/// 位置页：车辆最后停放位置 + 一键导航
/// 说明：蓝牙钥匙模块不提供车辆 GPS，这里记的是「最后一次连上车的手机位置」
struct LocationView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var ble: BLEKeyManager
    @ObservedObject private var spot = ParkSpot.shared

    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 24.2886, longitude: 116.1226),
        span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01))

    private var night: Bool { state.isNight }

    var body: some View {
        ZStack {
            MColor.bg(isNight: night).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                header
                mapCard
                infoCard
                Spacer(minLength: 0)
            }
        }
        .onAppear {
            spot.ensureAuth()
            spot.startLive()
            focusOnSpot()
        }
        .onDisappear { spot.stopLive() }
        .onChange(of: spot.lat) { _ in focusOnSpot() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                MStripe()
                Spacer()
                Text(state.plate)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8).fill(MColor.card(night)))
                    .foregroundColor(MColor.text(night))
            }
            Text("车辆位置")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(MColor.text(night))
                .padding(.top, 6)
            Text("蓝牙钥匙取不到车的 GPS，这份坐标是「你最后一次站在车边」时记下的")
                .font(.system(size: 11.5))
                .foregroundColor(MColor.sub(night))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    private var mapCard: some View {
        ZStack(alignment: .topTrailing) {
            mapView
                .frame(height: 380)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(MColor.line(night), lineWidth: 1))

            Button { focusOnSpot() } label: {
                Image(systemName: "location.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(MColor.text(night))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(MColor.card(night)))
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
            }
            .buttonStyle(.plain)
            .padding(12)
        }
        .padding(.horizontal, 22)
    }

    @ViewBuilder
    private var mapView: some View {
        if spot.hasSpot {
            Map(coordinateRegion: $region,
                interactionModes: [.pan, .zoom],
                showsUserLocation: true,
                annotationItems: [Pin(id: "car", coordinate: spot.coord)]) { p in
                MapAnnotation(coordinate: p.coordinate) {
                    carPin
                }
            }
        } else {
            Map(coordinateRegion: $region,
                interactionModes: [.pan, .zoom],
                showsUserLocation: true)
        }
    }

    private var carPin: some View {
        VStack(spacing: 2) {
            ZStack {
                Circle().fill(MColor.blue).frame(width: 34, height: 34)
                    .shadow(color: MColor.blue.opacity(0.4), radius: 8, y: 3)
                Image(systemName: "car.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
            }
            Text("我的车")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(Color.black.opacity(0.65)))
        }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11).fill(MColor.blue.opacity(0.16)).frame(width: 40, height: 40)
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(MColor.blueLight)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(spot.hasSpot ? "最后停放位置" : "还没有停放记录")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(MColor.text(night))
                    Text(spot.hasSpot ? "\(spot.timeText) · \(spot.distanceText)" : "连上车或点下面按钮记一次")
                        .font(.system(size: 11.5))
                        .foregroundColor(MColor.sub(night))
                }
                Spacer()
            }

            HStack(spacing: 10) {
                Button { navigate() } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.system(size: 14))
                        Text("导航过去")
                            .font(.system(size: 14.5, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: 14)
                        .fill(LinearGradient(colors: [Color(hex: 0x2F80E8), Color(hex: 0x1C63CB)],
                                             startPoint: .top, endPoint: .bottom)))
                }
                .buttonStyle(.plain)
                .disabled(!spot.hasSpot)
                .opacity(spot.hasSpot ? 1 : 0.45)

                Button { spot.markHere() } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "mappin.circle")
                            .font(.system(size: 14))
                        Text("标记这里")
                            .font(.system(size: 14.5, weight: .semibold))
                    }
                    .foregroundColor(MColor.text(night))
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: 14)
                        .fill(MColor.card(night))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(MColor.line(night), lineWidth: 1)))
                }
                .buttonStyle(.plain)
            }

            Text("提示：蓝牙连上车时自动更新；手机在车里时点「标记这里」最准。")
                .font(.system(size: 10.5))
                .foregroundColor(MColor.sub(night).opacity(0.75))
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(MColor.card(night))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(MColor.line(night), lineWidth: 1)))
        .padding(.horizontal, 22)
        .padding(.top, 14)
    }

    // MARK: - 地图操作

    private func focusOnSpot() {
        guard spot.hasSpot else { return }
        withAnimation(.easeInOut(duration: 0.5)) {
            region = MKCoordinateRegion(center: spot.coord,
                                        span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008))
        }
    }

    private func navigate() {
        guard spot.hasSpot else { return }
        let lat = spot.lat, lon = spot.lon
        let name = "我的车"
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "car"
        let amap = URL(string: "iosamap://path?sourceApplication=MKEY&dlat=\(lat)&dlon=\(lon)&dname=\(name)&dev=0&t=0")
        let apple = URL(string: "http://maps.apple.com/?daddr=\(lat),\(lon)&dirflg=d")

        if let amap, UIApplication.shared.canOpenURL(amap) {
            UIApplication.shared.open(amap)
        } else if let apple {
            UIApplication.shared.open(apple)
        }
    }
}

private struct Pin: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
}