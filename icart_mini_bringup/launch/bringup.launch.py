"""i-Cart mini bringup: ypspur-coordinator + driver node + URG LiDAR + static TF.

Usage:
  ros2 launch icart_mini_bringup bringup.launch.py
  ros2 launch icart_mini_bringup bringup.launch.py use_lidar:=false
  ros2 launch icart_mini_bringup bringup.launch.py ypspur_device:=/dev/ttyACM0
"""
import os

from ament_index_python.packages import get_package_share_directory
from launch import LaunchDescription
from launch.actions import DeclareLaunchArgument, ExecuteProcess, TimerAction
from launch.conditions import IfCondition, UnlessCondition
from launch.substitutions import LaunchConfiguration
from launch_ros.actions import Node


def generate_launch_description():
    share = get_package_share_directory('icart_mini_bringup')

    args = [
        DeclareLaunchArgument('ypspur_device', default_value='/dev/ypspur',
                              description='T-frog motor driver device'),
        DeclareLaunchArgument('ypspur_param',
                              default_value=os.path.join(share, 'config', 'icart-mini.param'),
                              description='YP-Spur robot parameter file'),
        DeclareLaunchArgument('ypspur_sim', default_value='false',
                              description='true: run ypspur-coordinator without device (no robot)'),
        DeclareLaunchArgument('use_lidar', default_value='true'),
        DeclareLaunchArgument('urg_port', default_value='/dev/urg',
                              description='Hokuyo URG serial device'),
        # LiDAR の取り付け位置(base_footprint 基準)。実機で測って修正すること。
        DeclareLaunchArgument('laser_x', default_value='0.0'),
        DeclareLaunchArgument('laser_z', default_value='0.2'),
    ]

    coordinator = ExecuteProcess(
        cmd=['ypspur-coordinator',
             '-p', LaunchConfiguration('ypspur_param'),
             '-d', LaunchConfiguration('ypspur_device'),
             '--reconnect'],
        name='ypspur_coordinator',
        output='screen',
        condition=UnlessCondition(LaunchConfiguration('ypspur_sim')),
    )
    coordinator_sim = ExecuteProcess(
        cmd=['ypspur-coordinator',
             '-p', LaunchConfiguration('ypspur_param'),
             '--without-device'],
        name='ypspur_coordinator',
        output='screen',
        condition=IfCondition(LaunchConfiguration('ypspur_sim')),
    )

    # coordinator の起動を少し待ってから接続する(接続できなければノード側でも再試行する)
    driver = TimerAction(period=2.0, actions=[Node(
        package='icart_mini_driver',
        executable='icart_mini_driver',
        parameters=[os.path.join(share, 'config', 'driver.yaml')],
        output='screen',
    )])

    lidar = Node(
        package='urg_node',
        executable='urg_node_driver',
        name='urg_node',
        parameters=[os.path.join(share, 'config', 'urg.yaml'),
                    {'serial_port': LaunchConfiguration('urg_port')}],
        condition=IfCondition(LaunchConfiguration('use_lidar')),
        output='screen',
    )

    laser_tf = Node(
        package='tf2_ros',
        executable='static_transform_publisher',
        arguments=['--x', LaunchConfiguration('laser_x'),
                   '--z', LaunchConfiguration('laser_z'),
                   '--frame-id', 'base_footprint', '--child-frame-id', 'laser'],
        condition=IfCondition(LaunchConfiguration('use_lidar')),
    )

    return LaunchDescription(args + [coordinator, coordinator_sim, driver, lidar, laser_tf])
