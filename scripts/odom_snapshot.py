#!/usr/bin/env python3
"""Print one /odom sample as: x y yaw v w  (prints 'nan ...' and exits 1 on timeout)."""
import math
import sys
import time

import rclpy
from nav_msgs.msg import Odometry


def main():
    rclpy.init()
    node = rclpy.create_node('odom_snapshot')
    got = []
    node.create_subscription(Odometry, 'odom', got.append, 10)
    deadline = time.time() + 5.0
    while not got and time.time() < deadline:
        rclpy.spin_once(node, timeout_sec=0.1)
    node.destroy_node()
    rclpy.shutdown()
    if not got:
        print('nan nan nan nan nan')
        sys.exit(1)
    m = got[-1]
    p, q = m.pose.pose.position, m.pose.pose.orientation
    yaw = 2.0 * math.atan2(q.z, q.w)
    print(f'{p.x:.4f} {p.y:.4f} {yaw:.4f} {m.twist.twist.linear.x:.4f} {m.twist.twist.angular.z:.4f}')


if __name__ == '__main__':
    main()
