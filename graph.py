import json
import math
from shapely.geometry import Polygon
import matplotlib.pyplot as plt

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

    # Add edges between vertices of different polygons if within distance threshold
    for i in range(len(vertices)):
        for j in range(i + 1, len(vertices)):
            node1 = vertices[i]
            node2 = vertices[j]
            distance = graph.heuristic(node1, node2)
            if distance <= distance_threshold:
                graph.add_edge(node1, node2, distance)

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

# Example usage
polygons = [
    [(0, 0), (2, 0), (1, 1)],
    [(1, 0), (3, 0), (2, 1)]
]
distance_threshold = 2.5

graph = create_graph_from_polygons(polygons, distance_threshold)
render_graph(graph)