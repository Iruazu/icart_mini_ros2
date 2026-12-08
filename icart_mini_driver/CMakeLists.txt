cmake_minimum_required(VERSION 3.16)
project(icart_mini_driver)

if(NOT CMAKE_CXX_STANDARD)
  set(CMAKE_CXX_STANDARD 17)
endif()
add_compile_options(-Wall -Wextra)

find_package(ament_cmake REQUIRED)
find_package(rclcpp REQUIRED)
find_package(geometry_msgs REQUIRED)
find_package(nav_msgs REQUIRED)
find_package(sensor_msgs REQUIRED)
find_package(tf2_ros REQUIRED)
find_package(ypspur REQUIRED)

add_executable(icart_mini_driver src/icart_mini_driver_node.cpp)
target_include_directories(icart_mini_driver PRIVATE ${ypspur_INCLUDE_DIRS})
target_link_libraries(icart_mini_driver
  rclcpp::rclcpp
  ${geometry_msgs_TARGETS}
  ${nav_msgs_TARGETS}
  ${sensor_msgs_TARGETS}
  tf2_ros::tf2_ros
  ypspur
)

install(TARGETS icart_mini_driver DESTINATION lib/${PROJECT_NAME})

ament_package()
