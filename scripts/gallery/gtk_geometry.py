"""Convert GTK4 AT-SPI window coordinates to X11 surface pixels on Xvfb."""


def surface_inset(frame, panels):
    # GTK's solid-csd frame includes the resize border. Child positions are
    # relative to its inside edge. Use only the full client panel below the
    # header and require both axes to independently report the same border.
    _, _, width, height = frame
    clients = [
        (y, w, h) for x, y, w, h in panels if x == 0 and y > 0 and w > 0 and h > 0
    ]
    if len(clients) == 1:
        y, w, h = clients[0]
        extra = width - w
        if extra == height - y - h and extra >= 0 and extra % 2 == 0:
            return extra // 2
    raise ValueError(f"Ambiguous GTK surface extents: {frame}, {panels}")


def surface_rect(rect, inset, scale):
    x, y, width, height = rect
    return [(x + inset) * scale, (y + inset) * scale, width * scale, height * scale]
