// Copyright (c) 2026 Iruazu
// SPDX-License-Identifier: BSD-3-Clause
//
// YP-Spur <-> ROS 2 bridge for i-Cart mini.
//   sub: cmd_vel (geometry_msgs/Twist)
//   pub: odom (nav_msgs/Odometry), joint_states, TF odom -> base_footprint
//
// Requires ypspur-coordinator to be running (see icart_mini_bringup).

#include <ypspur.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <memory>
#include <string>

#include "geometry_msgs/msg/transform_stamped.hpp"
#include "geometry_msgs/msg/twist.hpp"
#include "nav_msgs/msg/odometry.hpp"
#include "rclcpp/rclcpp.hpp"
#include "sensor_msgs/msg/joint_state.hpp"
#include "tf2_ros/transform_broadcaster.h"

using namespace std::chrono_literals;

class ICartMiniDriver : public rclcpp::Node
{
public:
  ICartMiniDriver()
  : Node("icart_mini_driver")
  {
    odom_frame_ = declare_parameter<std::string>("odom_frame_id", "odom");
    base_frame_ = declare_parameter<std::string>("base_frame_id", "base_footprint");
    publish_tf_ = declare_parameter<bool>("publish_tf", true);
    left_joint_ = declare_parameter<std::string>("left_wheel_joint", "left_wheel_joint");
    right_joint_ = declare_parameter<std::string>("right_wheel_joint", "right_wheel_joint");
    const double hz = declare_parameter<double>("loop_hz", 50.0);
    cmd_timeout_ = declare_parameter<double>("cmd_vel_timeout", 0.5);
    max_v_ = declare_parameter<double>("max_linear_vel", 0.5);
    max_w_ = declare_parameter<double>("max_angular_vel", 1.5);
    acc_v_ = declare_parameter<double>("linear_accel", 1.0);
    acc_w_ = declare_parameter<double>("angular_accel", 2.0);
    msq_key_ = declare_parameter<int>("ypspur_msq_key", 0);  // 0 = default key

    odom_pub_ = create_publisher<nav_msgs::msg::Odometry>("odom", 10);
    js_pub_ = create_publisher<sensor_msgs::msg::JointState>("joint_states", 10);
    tf_broadcaster_ = std::make_unique<tf2_ros::TransformBroadcaster>(*this);
    cmd_sub_ = create_subscription<geometry_msgs::msg::Twist>(
      "cmd_vel", 10, [this](geometry_msgs::msg::Twist::ConstSharedPtr msg) {on_cmd_vel(*msg);});

    timer_ = create_wall_timer(
      std::chrono::duration<double>(1.0 / std::max(hz, 1.0)), [this]() {loop();});
  }

  ~ICartMiniDriver() override
  {
    if (connected_) {
      Spur_vel(0.0, 0.0);
    }
  }

private:
  bool connect()
  {
    const int ret = (msq_key_ == 0) ? Spur_init() : Spur_initex(msq_key_);
    if (ret < 0) {
      RCLCPP_WARN_THROTTLE(
        get_logger(), *get_clock(), 3000,
        "Cannot connect to ypspur-coordinator. Is it running?");
      return false;
    }
    Spur_set_vel(max_v_);
    Spur_set_accel(acc_v_);
    Spur_set_angvel(max_w_);
    Spur_set_angaccel(acc_w_);
    if (first_connect_) {
      Spur_set_pos_GL(0.0, 0.0, 0.0);
      first_connect_ = false;
    }
    Spur_vel(0.0, 0.0);
    RCLCPP_INFO(get_logger(), "Connected to ypspur-coordinator.");
    return true;
  }

  void on_cmd_vel(const geometry_msgs::msg::Twist & msg)
  {
    last_cmd_time_ = now();
    if (!connected_) {
      return;
    }
    const double v = std::clamp(msg.linear.x, -max_v_, max_v_);
    const double w = std::clamp(msg.angular.z, -max_w_, max_w_);
    Spur_vel(v, w);
    stopped_by_timeout_ = false;
  }

  void loop()
  {
    if (!connected_ || YP_get_error_state()) {
      if (connected_) {
        RCLCPP_ERROR(get_logger(), "Lost ypspur-coordinator. Reconnecting...");
      }
      connected_ = connect();
      if (!connected_) {
        return;
      }
    }

    // Safety: stop if cmd_vel stops arriving.
    if (!stopped_by_timeout_ && cmd_timeout_ > 0.0 &&
      (now() - last_cmd_time_).seconds() > cmd_timeout_)
    {
      Spur_vel(0.0, 0.0);
      stopped_by_timeout_ = true;
    }

    publish_state();
  }

  void publish_state()
  {
    double x = 0, y = 0, yaw = 0, v = 0, w = 0;
    const double t = Spur_get_pos_GL(&x, &y, &yaw);
    Spur_get_vel(&v, &w);
    // YP-Spur returns the measurement time (UNIX seconds); fall back to now().
    const rclcpp::Time stamp = (t > 0.0) ?
      rclcpp::Time(static_cast<int64_t>(t * 1e9), RCL_ROS_TIME) : now();

    geometry_msgs::msg::Quaternion q;
    q.z = std::sin(yaw / 2.0);
    q.w = std::cos(yaw / 2.0);

    nav_msgs::msg::Odometry odom;
    odom.header.stamp = stamp;
    odom.header.frame_id = odom_frame_;
    odom.child_frame_id = base_frame_;
    odom.pose.pose.position.x = x;
    odom.pose.pose.position.y = y;
    odom.pose.pose.orientation = q;
    odom.twist.twist.linear.x = v;
    odom.twist.twist.angular.z = w;
    for (int i : {0, 7, 35}) {odom.pose.covariance[i] = 0.01;}
    for (int i : {14, 21, 28}) {odom.pose.covariance[i] = 1e6;}
    for (int i : {0, 35}) {odom.twist.covariance[i] = 0.01;}
    for (int i : {7, 14, 21, 28}) {odom.twist.covariance[i] = 1e6;}
    odom_pub_->publish(odom);

    if (publish_tf_) {
      geometry_msgs::msg::TransformStamped tf;
      tf.header = odom.header;
      tf.child_frame_id = base_frame_;
      tf.transform.translation.x = x;
      tf.transform.translation.y = y;
      tf.transform.rotation = q;
      tf_broadcaster_->sendTransform(tf);
    }

    double ang_r = 0, ang_l = 0, vel_r = 0, vel_l = 0;
    YP_get_wheel_ang(&ang_r, &ang_l);  // signature: (theta_r, theta_l)
    YP_get_wheel_vel(&vel_r, &vel_l);
    sensor_msgs::msg::JointState js;
    js.header.stamp = stamp;
    js.name = {left_joint_, right_joint_};
    js.position = {ang_l, ang_r};
    js.velocity = {vel_l, vel_r};
    js_pub_->publish(js);
  }

  std::string odom_frame_, base_frame_, left_joint_, right_joint_;
  bool publish_tf_{true};
  double cmd_timeout_{0.5}, max_v_{0.5}, max_w_{1.5}, acc_v_{1.0}, acc_w_{2.0};
  int msq_key_{0};
  bool connected_{false}, first_connect_{true}, stopped_by_timeout_{true};
  rclcpp::Time last_cmd_time_{0, 0, RCL_ROS_TIME};

  rclcpp::Publisher<nav_msgs::msg::Odometry>::SharedPtr odom_pub_;
  rclcpp::Publisher<sensor_msgs::msg::JointState>::SharedPtr js_pub_;
  rclcpp::Subscription<geometry_msgs::msg::Twist>::SharedPtr cmd_sub_;
  std::unique_ptr<tf2_ros::TransformBroadcaster> tf_broadcaster_;
  rclcpp::TimerBase::SharedPtr timer_;
};

int main(int argc, char ** argv)
{
  rclcpp::init(argc, argv);
  rclcpp::spin(std::make_shared<ICartMiniDriver>());
  rclcpp::shutdown();
  return 0;
}
