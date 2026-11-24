export interface TreeNode {
    name: string;
    size: number;
    dir?: boolean;
    children?: TreeNode[];
}

export interface Status {
    scanning: boolean;
    hasData: boolean;
    files: number;
    dirs: number;
    totalBytes: number;
    lastScanUnix: number;
    durationSec: number;
    nextScanUnix: number;
    progress: number;
    root: string;
    diskTotal?: number;
    diskUsed?: number;
    diskFree?: number;
    error?: string;
}

export interface TreeResult {
    status: Status;
    tree: TreeNode | null;
}

export interface VolumeInfo {
    id: string;
    label: string;
    // File manager link template with {vol} and {path}; absent = not configured.
    openUrl?: string;
    status: Status;
}
