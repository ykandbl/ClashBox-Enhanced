import { ConnectionInfo } from "proxy_core"
import { universalSearch } from "../utils/SmartSearchUtil"
import { BaseDataSource } from "./BaseDataSource"

/**
 * 连接数据源
 */
@Observed
export class ConnectItemDataSource extends BaseDataSource<ConnectionInfo> {
  private dataArray: ConnectionInfo[] = []
  private lastDataArray: ConnectionInfo[] = []

  public totalCount(): number {
    return this.dataArray.length
  }

  public getData(index: number): ConnectionInfo {
    return this.dataArray[index]
  }

  public getTotslData(): ConnectionInfo[] {
    return this.dataArray
  }

  public addData(index: number, data: ConnectionInfo): void {
    this.dataArray.splice(index, 0, data)
    this.notifyDataAdd(index)
  }

  public pushData(data: ConnectionInfo[]): void {
    this.dataArray = data
    // 缓存数组
    this.lastDataArray = data
    this.notifyDataReload()
  }

  public searchData(keyword: string) {
    const normalized = keyword.trim().toLowerCase()
    if (!normalized) {
      this.restoreData()
      return
    }
    const tokens = normalized.split(/\s+/).filter((t: string): boolean => t.length > 0)
    const source = this.lastDataArray
    this.dataArray = source.filter((item: ConnectionInfo): boolean => {
      const m = item.metadata
      const haystack = [
        m?.network ?? '',
        m?.host ?? '',
        m?.sniffHost ?? '',
        m?.remoteDestination ?? '',
        m?.destinationIP ?? '',
        m?.process ?? '',
        item.rule ?? '',
        (item.chains ?? []).join(' ')
      ].join(' ').toLowerCase()
      return tokens.every((token: string): boolean => haystack.indexOf(token) >= 0)
    })
    this.notifyDataReload()
  }

  public restoreData() {
    this.dataArray = this.lastDataArray
    this.notifyDataReload()
  }

  // 删除全部数据
  public clear(): void {
    this.empty()
    this.lastDataArray = []
    this.refresh()
  }

  public empty(): void {
    this.dataArray = []
  }
  public refresh(): void {
    this.notifyDataReload()
  }
}