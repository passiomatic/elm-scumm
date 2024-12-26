import json
import math
from shapely.geometry import Polygon
import matplotlib.pyplot as plt
import heapq

class Graph:
    def __init__(self):
        self.nodes = {}
        self.edges = {}
        self.vertex_id_map = {}
        self.next_id = 0

    def add_node(self, node):
        if node not in self.nodes:
            self.nodes[node] = []
            self.edges[node] = []
            self.vertex_id_map[node] = self.next_id
            self.next_id += 1

    def add_edge(self, node1, node2, weight):
        self.edges[node1].append((node2, weight))
        self.edges[node2].append((node1, weight))

    def heuristic(self, node1, node2):
        return math.sqrt((node1[0] - node2[0]) ** 2 + (node1[1] - node2[1]) ** 2)

    def to_dict(self):
        return {
            "nodes": {self.vertex_id_map[node]: node for node in self.nodes},
            "edges": {self.vertex_id_map[node]: [(self.vertex_id_map[neighbor], weight) for neighbor, weight in neighbors] for node, neighbors in self.edges.items()}
        }

    def a_star(self, start, goal):
        open_set = []
        heapq.heappush(open_set, (0, start))
        came_from = {}
        g_score = {node: float('inf') for node in self.nodes}
        g_score[start] = 0
        f_score = {node: float('inf') for node in self.nodes}
        f_score[start] = self.heuristic(start, goal)

        while open_set:
            _, current = heapq.heappop(open_set)

            if current == goal:
                path = []
                while current in came_from:
                    path.append(current)
                    current = came_from[current]
                path.append(start)
                return path[::-1]

            for neighbor, weight in self.edges[current]:
                tentative_g_score = g_score[current] + weight
                if tentative_g_score < g_score[neighbor]:
                    came_from[neighbor] = current
                    g_score[neighbor] = tentative_g_score
                    f_score[neighbor] = g_score[neighbor] + self.heuristic(neighbor, goal)
                    heapq.heappush(open_set, (f_score[neighbor], neighbor))

        return None

def create_graph_from_polygons(polygons, distance_threshold):
    graph = Graph()
    vertices = []
    polygon_objects = [Polygon(polygon) for polygon in polygons]

    # Add nodes and edges within each polygon
    for polygon in polygons:
        for i in range(len(polygon)):
            node1 = tuple(polygon[i])
            node2 = tuple(polygon[(i + 1) % len(polygon)])
            graph.add_node(node1)
            graph.add_node(node2)
            weight = graph.heuristic(node1, node2)
            graph.add_edge(node1, node2, weight)
            vertices.append(node1)

    # Add edges between vertices of different polygons if within distance threshold and in overlapping regions
    # for i in range(len(vertices)):
    #     for j in range(i + 1, len(vertices)):
    #         node1 = vertices[i]
    #         node2 = vertices[j]
    #         distance = graph.heuristic(node1, node2)
    #         if distance <= distance_threshold:
    #             # Check if the nodes are in the same polygon or in overlapping regions
    #             in_same_polygon = any(node1 in polygon and node2 in polygon for polygon in polygons)
    #             in_overlap_region = any(polygon_objects[k].intersects(polygon_objects[l]) and node1 in polygon_objects[k].exterior.coords and node2 in polygon_objects[l].exterior.coords for k in range(
    #                 len(polygon_objects)) for l in range(k + 1, len(polygon_objects)))
    #             if in_same_polygon or in_overlap_region:
    #                 graph.add_edge(node1, node2, distance)

    #             graph.add_edge(node1, node2, distance)

    # Detect and handle overlapping regions
    for i in range(len(polygon_objects)):
        for j in range(i + 1, len(polygon_objects)):
            overlap = polygon_objects[i].intersection(polygon_objects[j])
            if not overlap.is_empty:
                overlap_vertices = list(overlap.exterior.coords)
                for k in range(len(overlap_vertices)):
                    node1 = tuple(overlap_vertices[k])
                    node2 = tuple(overlap_vertices[(k + 1) % len(overlap_vertices)])
                    graph.add_node(node1)
                    graph.add_node(node2)
                    weight = graph.heuristic(node1, node2)
                    graph.add_edge(node1, node2, weight)

    return graph

def render_graph(graph):
    fig, ax = plt.subplots()
    for node, edges in graph.edges.items():
        x1, y1 = node
        for edge in edges:
            (x2, y2), _ = edge
            ax.plot([x1, x2], [y1, y2], 'k-')
    for node in graph.nodes:
        x, y = node
        ax.plot(x, y, 'ro')
        ax.text(x, y, f'{graph.vertex_id_map[node]}', fontsize=12, ha='right')

    # Invert the Y-axis
    ax.invert_yaxis()

    plt.show()

def find_shortest_path(graph, start, end, distance_threshold):
    # Add start and end points to the graph
    graph.add_node(start)
    graph.add_node(end)

    start_connected = False
    end_connected = False

    for node in graph.nodes:
        if node != start: #and graph.heuristic(start, node) <= distance_threshold:
            graph.add_edge(start, node, graph.heuristic(start, node))
            start_connected = True
        if node != end: #and graph.heuristic(end, node) <= distance_threshold:
            graph.add_edge(end, node, graph.heuristic(end, node))
            end_connected = True

    if not start_connected or not end_connected:
        print("Start or end point not connected to the graph.")
        return None

    # Find the shortest path using A*
    path = graph.a_star(start, end)

    # Remove start and end points from the graph
    del graph.nodes[start]
    del graph.nodes[end]
    del graph.edges[start]
    del graph.edges[end]

    return path

# Example usage
polygons = [
    [(0, 0), (2, 0), (1, 1)],
    [(1, 0), (3, 0), (2, 1)]
]
distance_threshold = 0.1

graph = create_graph_from_polygons(polygons, distance_threshold)
# start = (1.0, 0.8)
# end = (2, 0.8)
# path = find_shortest_path(graph, start, end, distance_threshold)
# print("Path:", path)
render_graph(graph)