// @primer/octicons は型の定義を持たないので、使う分だけ書く。
declare module "@primer/octicons" {
  const octicons: Record<string, { toSVG(options?: { width?: number; height?: number }): string } | undefined>;
  export default octicons;
}
