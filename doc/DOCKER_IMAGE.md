# Docker 部署说明

## 1. 当前 Dockerfile 行为

当前 `backend/Dockerfile` 使用两阶段构建：

1. 使用 Maven 镜像打包 Spring Boot Jar
2. 使用 JRE 镜像运行应用

运行镜像只复制应用 Jar，建表脚本随 Jar 发布。构建时不需要本地数据库。

**旧工作区升级注意：** 旧版本曾跟踪 `backend/moto.db` 和 `moto.db.bak`。首次拉取取消跟踪的提交前，请停止使用该库的应用，并将需要保留的数据库及备份复制到仓库外。拉取后如有需要再恢复本地文件。独立挂载在仓库外的数据库不受 Git 拉取影响。

## 2. 构建镜像

在 `backend` 目录执行：

```powershell
docker build -t moto-app:latest .
```

自动发布脚本 `scripts/release-moto.ps1` 使用本机 Maven 在 `backend` 下执行 clean package，再用 `Dockerfile.release` 构建。其专用忽略文件只允许目标 Jar 进入构建上下文。不再使用旧的 `D:\Docker\moto-build` 目录，也不要将本地数据库复制到构建目录。

## 3. 本地运行

### 3.1 推荐方式

把数据库文件从宿主机挂载进容器。先确认宿主机路径是文件；首次部署可预先创建空文件，已有数据库不要覆盖。

```powershell
docker run -d `
  --name moto-app `
  -p 12813:18080 `
  -v D:\Docker\moto\moto.db:/app/moto.db `
  moto-app:latest
```

访问地址：

- `http://127.0.0.1:12813`

### 3.2 不推荐方式

```powershell
docker run -d --name moto-app -p 12813:18080 moto-app:latest
```

风险：

- 未挂载时，应用在容器内新建空库并初始化表结构。
- 删除容器会丢失其中的数据。

## 4. 常用命令

查看容器：

```powershell
docker ps
```

查看日志：

```powershell
docker logs -f moto-app
```

停止容器：

```powershell
docker stop moto-app
```

删除容器：

```powershell
docker rm -f moto-app
```

查看镜像：

```powershell
docker images
```

## 5. 生产建议

推荐最少做到以下几点：

1. 构建时使用 backend 目录下的 Dockerfile 和 .dockerignore
2. 通过 volume 明确挂载数据库文件
3. 备份宿主机数据库文件
4. 把镜像与数据分离管理
5. 发布前确认使用的是生产库而不是测试库
