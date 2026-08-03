# flutter_zenoh_direct

A **Flutter app that controls a Trossen Interbotix PincherX-100 arm directly
over [Zenoh](https://zenoh.io), with no gateway node.** The app is itself a
participant on the robot's `rmw_zenoh` fabric: it speaks the ROS 2 wire format
(CDR payloads + the `rmw_zenoh` attachment) straight to the Interbotix `xs_sdk`
node.

This is the **direct** demo. Its sibling, **`flutter_zenoh_gateway`**, takes the
opposite approach — a dumb JSON client behind a robot-side C++ Zenoh↔ROS gateway
node. The two are deliberately different philosophies, not a runtime toggle.

## What it does

- **Reads** `/px100/joint_states`: decodes the ROS 2 CDR payload, runs px100
  **forward kinematics**, and shows the **live gripper xyz** with a freshness
  indicator.
- **Writes** a pose by publishing a `JointGroupCommand` directly to `xs_sdk`
  (CDR body + the 33-byte `rmw_zenoh` attachment), **fire-and-forget**.

No gateway, no `rosbridge`, no `foxglove_bridge` — the app is the ROS-over-Zenoh
client.

## Repository layout

```
flutter_zenoh_direct/
├── app/                 the Flutter app (MVVM + Riverpod)
├── ros-docker/          docker composes to run the robot side (sim / hardware)
├── LICENSE              Apache-2.0
└── README.md            you are here
```

## Zenoh binding version

This app targets **[`zenoh_dart`](https://pub.dev/packages/zenoh_dart) `^0.20.0`**,
pinned in `app/pubspec.yaml` and fetched from pub.dev like any other dependency —
prebuilt native libraries included, no submodule and no native toolchain needed.

Up to and including the EF IoT webinar (June 2026) the binding was vendored as a
git submodule pinned at `zenoh_dart` v0.19.0. That pre-migration state is tagged
**`v0.19.0-compat`** if you need to reproduce it.

## Prerequisites

- **Flutter** (stable) with Linux desktop enabled.
- **Docker** + the **`px100-robot`** image. Pull and retag the published copy,
  or override with `PX100_IMAGE`:
  ```
  docker pull ghcr.io/hugo-bluecorn/px100-robot:latest
  docker tag  ghcr.io/hugo-bluecorn/px100-robot:latest px100-robot:dev
  ```
- A **graphical session** (`DISPLAY`) for the app window and rviz.
- A plain `git clone` is enough — the `zenoh_dart` binding arrives through
  `flutter pub get` (see [Zenoh binding version](#zenoh-binding-version)).

## Run it — simulator (no hardware)

```
xhost +local:
docker compose -f ros-docker/compose.sim-rviz-hostnet.yaml up
# in another terminal:
cd app && flutter run -d linux
```

In the app, connect to **`tcp/127.0.0.1:7447`**. The gripper readout tracks the
simulated arm; commanding **Home** / **Sleep** moves it and rviz mirrors the
motion. Tear down with:

```
docker compose -f ros-docker/compose.sim-rviz-hostnet.yaml down
```

## Run it — real arm (hardware)

The hardware path needs the physical PincherX-100, its 12V PSU, and the U2D2
adapter enumerated as `/dev/ttyDXL`. On a **fresh plug**, the U2D2 bus needs a
one-time **cold-start warmup** before the stack will publish joint states. The
warmup script and full hardware procedure live in the sibling stack repo,
**[`bluecorn/pincherx-100-docker-lyrical`](https://github.com/hugo-bluecorn/pincherx-100-docker-lyrical)**
(`scripts/arm-warmup.sh`, expect `5/5` motors).

```
# 1. warm the U2D2 bus (from a checkout of the sibling stack repo)
./scripts/arm-warmup.sh        # expect 5/5 motors
# 2. let the container reach your X server
xhost +local:
# 3. bring up the real-arm stack + rviz (host networking)
docker compose -f ros-docker/compose.hardware-rviz-hostnet.yaml up
# 4. another terminal:
cd app && flutter run -d linux
```

Connect to **`tcp/127.0.0.1:7447`**, command **Sleep** then **Home** — the real
arm moves and rviz mirrors it. Park the arm folded (command **Sleep**) before
tearing down.

> **Networking note.** The steps above use the **host-net** compose
> (`compose.hardware-rviz-hostnet.yaml`), which is the most robust: `rmw_zenohd`
> binds the host's `:7447` directly, so the app connects with no docker-bridge in
> the path. A bridge variant with a published port
> (`compose.hardware-rviz.yaml`, connect `tcp/localhost:7447`) also exists, but on
> some host networks the host cannot forward into docker bridge networks and the
> app's connection will fail — prefer the `-hostnet` variant there (it mirrors the
> sim compose's host-net default).

## The wire — what the app puts on Zenoh

The app is a direct `rmw_zenoh` participant. Every publication carries the ROS 2
key (`<domain_id>/<topic>/<type>/<type_hash>`), a CDR payload, and the mandatory
`rmw_zenoh` attachment (sequence number, source timestamp, source GID). The app
mints these itself — there is no translation node in between.

## License

Apache-2.0 — see [LICENSE](LICENSE). © 2026 Bluecorn. A proof-of-concept, not a
commercial product.
